package cl.luciano.validador

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.nfc.NfcAdapter
import android.nfc.Tag
import android.nfc.tech.IsoDep
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * MainActivity del validador con lector HCE siempre activo.
 * Soporta dos fuentes NFC:
 *   1. NFC integrado del tablet (via NfcAdapter + IsoDep)
 *   2. ACR1552U IV via USB OTG (via UsbNfcReader + CCID)
 *
 * Auto-detecta: si no hay NFC integrado, busca el ACR1552U IV por USB.
 */
class MainActivity : FlutterActivity() {
    private val CHANNEL_READER = "cl.luciano.validador/nfc_hce_reader"

    private val BIPWAY_AID = byteArrayOf(
        0xF0.toByte(), 0x01, 0x02, 0x03, 0x04, 0x05, 0x06
    )

    private var flutterChannel: MethodChannel? = null
    private var readerActive = false
    private var nfcAdapter: NfcAdapter? = null

    // USB NFC support
    private var usbNfcReader: UsbNfcReader? = null
    private var usbReaderActive = false
    private val mainHandler = Handler(Looper.getMainLooper())

    // USB permission receiver
    private val usbReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == ACTION_USB_PERMISSION) {
                val device = intent.getParcelableExtra<UsbDevice>(UsbManager.EXTRA_DEVICE)
                val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                if (granted && device != null) {
                    Log.d(TAG, "USB permission granted")
                    connectUsbReader(device)
                } else {
                    Log.e(TAG, "USB permission denied")
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Bloquear screenshots y grabación de pantalla del validador
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Register USB permission receiver
        val filter = IntentFilter(ACTION_USB_PERMISSION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(usbReceiver, filter, RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(usbReceiver, filter)
        }

        flutterChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_READER)
        flutterChannel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "startReading" -> {
                    startNfcAuto()
                    result.success(true)
                }
                "stopReading" -> {
                    stopAllNfc()
                    result.success(true)
                }
                "canReadHce" -> {
                    result.success(nfcAdapter != null || usbNfcReader?.isAvailable() == true)
                }
                "getNfcSource" -> {
                    result.success(getNfcSource())
                }
                "diagnoseAcr1552u" -> {
                    diagnoseAcr1552u(result)
                }
                "runReadTest" -> {
                    val attempts = call.argument<Int>("attempts") ?: 10
                    runReadTest(attempts, result)
                }
                "testApduSequences" -> {
                    testApduSequences(result)
                }
                "startCardMonitor" -> {
                    startCardMonitor(result)
                }
                "stopCardMonitor" -> {
                    stopCardMonitor(result)
                }
                "getDiagnosticLog" -> {
                    result.success(usbNfcReader?.getDiagnosticLog() ?: "No hay log")
                }
                "clearDiagnosticLog" -> {
                    usbNfcReader?.clearDiagnosticLog()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * Auto-detectar fuente NFC y iniciar.
     * Prioridad: NFC integrado > USB ACR1552U IV
     */
    private fun startNfcAuto() {
        // Intentar NFC integrado primero
        nfcAdapter = NfcAdapter.getDefaultAdapter(this)
        if (nfcAdapter != null) {
            startNfcReader()
            return
        }

        // Sin NFC integrado — intentar USB
        Log.d(TAG, "NFC integrado no disponible, buscando ACR1552U IV USB...")
        val usbManager = getSystemService(Context.USB_SERVICE) as UsbManager
        val device = usbNfcReader?.findDevice() ?: run {
            val reader = UsbNfcReader(this)
            usbNfcReader = reader
            reader.findDevice()
        }

        if (device != null) {
            // Solicitar permiso USB si no lo tiene
            if (usbManager.hasPermission(device)) {
                connectUsbReader(device)
            } else {
                Log.d(TAG, "Solicitando permiso USB...")
                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val permissionIntent = PendingIntent.getBroadcast(
                    this, 0, Intent(ACTION_USB_PERMISSION), flags
                )
                usbManager.requestPermission(device, permissionIntent)
            }
        } else {
            Log.w(TAG, "No se encontró ACR1552U IV USB")
        }
    }

    private fun connectUsbReader(device: UsbDevice) {
        val reader = usbNfcReader ?: UsbNfcReader(this)
        usbNfcReader = reader

        if (reader.open(device)) {
            // Encender chip ICC
            reader.powerOnIcc()
            startUsbNfcReader()
        } else {
            Log.e(TAG, "No se pudo abrir ACR1552U IV")
        }
    }

    private fun startUsbNfcReader() {
        if (usbReaderActive) return
        usbReaderActive = true

        Thread {
            Log.d(TAG, "USB NFC Reader iniciado — esperando tags...")
            while (usbReaderActive) {
                try {
                    val text = usbNfcReader?.readBipWayTag()
                    if (text != null) {
                        Log.d(TAG, "USB LEído: $text")
                        // Enviar a Flutter en el main thread
                        mainHandler.post {
                            flutterChannel?.invokeMethod("onTagRead", text)
                        }
                        Thread.sleep(3000) // cooldown
                    } else {
                        Thread.sleep(500) // poll interval
                    }
                } catch (e: Exception) {
                    Log.e(TAG, "USB read error: ${e.message}")
                    Thread.sleep(2000)
                }
            }
        }.start()

        readerActive = true
        Log.d(TAG, "USB NFC Reader activado")
    }

    private fun stopUsbNfcReader() {
        usbReaderActive = false
        usbNfcReader?.close()
        usbNfcReader = null
        Log.d(TAG, "USB NFC Reader desactivado")
    }

    private fun stopAllNfc() {
        // Detener NFC integrado
        nfcAdapter?.disableReaderMode(this)
        // Detener USB
        stopUsbNfcReader()
        readerActive = false
        Log.d(TAG, "Todos los lectores NFC desactivados")
    }

    private fun getNfcSource(): String {
        return when {
            nfcAdapter != null -> "builtin"
            usbNfcReader?.isAvailable() == true -> "usb"
            else -> "none"
        }
    }

    // === NFC Integrado (código original) ===

    private fun startNfcReader() {
        nfcAdapter = NfcAdapter.getDefaultAdapter(this)
        if (nfcAdapter == null) {
            Log.w(TAG, "NFC no disponible")
            return
        }

        val intent = Intent(this, javaClass).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getActivity(this, 0, intent, flags)

        val readerFlags = NfcAdapter.FLAG_READER_NFC_A or
                          NfcAdapter.FLAG_READER_NFC_B or
                          NfcAdapter.FLAG_READER_NFC_F or
                          NfcAdapter.FLAG_READER_NFC_V

        nfcAdapter!!.enableReaderMode(this, object : NfcAdapter.ReaderCallback {
            override fun onTagDiscovered(tag: Tag) {
                Log.d(TAG, "Tag descubierto: ${tag.techList.joinToString()}")
                handleTag(tag)
            }
        }, readerFlags, null)

        readerActive = true
        Log.d(TAG, "NFC Reader integrado activado")
    }

    private fun stopNfcReader() {
        nfcAdapter?.disableReaderMode(this)
        readerActive = false
        Log.d(TAG, "NFC Reader integrado desactivado")
    }

    private fun handleTag(tag: Tag) {
        try {
            val isoDep = IsoDep.get(tag)
            if (isoDep != null) {
                isoDep.connect()
                Log.d(TAG, "IsoDep conectado")

                val selectAid = buildSelectAid(BIPWAY_AID)
                val selectResponse = isoDep.transceive(selectAid)
                Log.d(TAG, "SELECT AID: ${bytesToHex(selectResponse)}")

                if (selectResponse.size >= 2 && selectResponse[selectResponse.size - 2] == 0x90.toByte()) {
                    Log.d(TAG, "AID BipWay seleccionado!")

                    val readCmd = byteArrayOf(0x00.toByte(), 0xB0.toByte(), 0x00.toByte(), 0x00.toByte(), 0x00.toByte())
                    val readResponse = isoDep.transceive(readCmd)
                    Log.d(TAG, "READ: ${bytesToHex(readResponse)}")

                    if (readResponse.size >= 2 && readResponse[readResponse.size - 2] == 0x90.toByte()) {
                        val data = readResponse.copyOf(readResponse.size - 2)
                        val text = parseNdefText(data)
                        if (text != null) {
                            Log.d(TAG, "LEído: $text")
                            flutterChannel?.invokeMethod("onTagRead", text)
                            isoDep.close()
                            return
                        }
                    }

                    val getDataCmd = byteArrayOf(0x80.toByte(), 0xCA.toByte(), 0x00.toByte(), 0x00.toByte(), 0x00.toByte())
                    val getDataResponse = isoDep.transceive(getDataCmd)
                    Log.d(TAG, "GET DATA: ${bytesToHex(getDataResponse)}")

                    if (getDataResponse.size >= 2 && getDataResponse[getDataResponse.size - 2] == 0x90.toByte()) {
                        val data = getDataResponse.copyOf(getDataResponse.size - 2)
                        val text = parseNdefText(data)
                        if (text != null) {
                            Log.d(TAG, "LEído: $text")
                            flutterChannel?.invokeMethod("onTagRead", text)
                            isoDep.close()
                            return
                        }
                    }
                }

                isoDep.close()
            } else {
                val ndef = android.nfc.tech.Ndef.get(tag)
                if (ndef != null) {
                    ndef.connect()
                    val message = ndef.ndefMessage
                    if (message != null) {
                        val records = message.records
                        if (records.isNotEmpty()) {
                            val record = records[0]
                            val payload = record.payload
                            if (payload.isNotEmpty() && payload[0] == 0x02.toByte()) {
                                val text = String(payload.copyOfRange(3, payload.size), Charsets.UTF_8)
                                Log.d(TAG, "NDEF: $text")
                                flutterChannel?.invokeMethod("onTagRead", text)
                                ndef.close()
                                return
                            }
                        }
                    }
                    ndef.close()
                }
            }

            Log.d(TAG, "No se pudieron leer datos del tag")

        } catch (e: Exception) {
            Log.e(TAG, "Error: ${e.message}")
        }
    }

    private fun buildSelectAid(aid: ByteArray): ByteArray {
        val cmd = ByteArray(5 + aid.size + 1)  // +1 para Le=0x00
        cmd[0] = 0x00.toByte()
        cmd[1] = 0xA4.toByte()
        cmd[2] = 0x04.toByte()
        cmd[3] = 0x00.toByte()
        cmd[4] = aid.size.toByte()
        System.arraycopy(aid, 0, cmd, 5, aid.size)
        cmd[5 + aid.size] = 0x00.toByte()  // Le = 0x00
        return cmd
    }

    private fun parseNdefText(data: ByteArray): String? {
        try {
            var offset = 0
            while (offset < data.size) {
                val header = data[offset].toInt() and 0xFF
                val tnf = header and 0x07
                val sr = (header shr 4) and 1
                offset++

                if (offset >= data.size) break
                val typeLength = data[offset].toInt() and 0xFF
                offset++

                val payloadLength = if (sr == 1) {
                    if (offset >= data.size) break
                    data[offset].toInt() and 0xFF
                } else {
                    if (offset + 3 >= data.size) break
                    ((data[offset].toInt() and 0xFF) shl 24) or
                    ((data[offset + 1].toInt() and 0xFF) shl 16) or
                    ((data[offset + 2].toInt() and 0xFF) shl 8) or
                    (data[offset + 3].toInt() and 0xFF)
                }
                offset += if (sr == 1) 1 else 4

                if (offset + typeLength > data.size) break
                val recordType = data[offset]
                offset += typeLength

                if (offset + payloadLength > data.size) break
                val payload = data.copyOfRange(offset, offset + payloadLength)
                offset += payloadLength

                if (tnf == 1 && typeLength == 1 && recordType == 0x54.toByte()) {
                    if (payload.size > 3) {
                        val langLen = (payload[0].toInt() and 0x3F)
                        val text = String(payload.copyOfRange(1 + langLen, payload.size), Charsets.UTF_8)
                        return text
                    }
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Parse error: ${e.message}")
        }
        return null
    }

    // =====================================================================
    //  DIAGNÓSTICO ACR1552U
    // =====================================================================

    private fun diagnoseAcr1552u(result: MethodChannel.Result) {
        Thread {
            try {
                val reader = usbNfcReader ?: UsbNfcReader(this)
                usbNfcReader = reader

                val device = reader.findDevice()
                if (device == null) {
                    mainHandler.post {
                        result.success(mapOf(
                            "success" to false,
                            "error" to "No se encontró ACR1552U IV en USB"
                        ))
                    }
                    return@Thread
                }

                Log.d(TAG, "DIAG: ACR1552U encontrado — abriendo conexión...")

                // Solicitar permiso USB si necesario
                val usbManager = getSystemService(Context.USB_SERVICE) as UsbManager
                if (!usbManager.hasPermission(device)) {
                    mainHandler.post {
                        result.success(mapOf(
                            "success" to false,
                            "error" to "Sin permiso USB — reconnectar el dispositivo"
                        ))
                    }
                    return@Thread
                }

                // Abrir conexión
                if (!reader.open(device)) {
                    mainHandler.post {
                        result.success(mapOf(
                            "success" to false,
                            "error" to "No se pudo abrir conexión USB al ACR1552U"
                        ))
                    }
                    return@Thread
                }

                Log.d(TAG, "DIAG: Conexión abierta — ejecutando diagnóstico...")

                // Ejecutar diagnóstico completo
                val diagnostics = reader.runDiagnostics()

                // Loguear resultados
                Log.d(TAG, "========== DIAGNÓSTICO ACR1552U ==========")
                for ((key, value) in diagnostics) {
                    Log.d(TAG, "  $key: $value")
                }
                Log.d(TAG, "===========================================")

                // Cerrar conexión (no queremos mantenerla abierta para diagnóstico)
                reader.close()

                mainHandler.post {
                    result.success(mapOf(
                        "success" to true,
                        "diagnostics" to diagnostics
                    ))
                }
            } catch (e: Exception) {
                Log.e(TAG, "DIAG error: ${e.message}", e)
                mainHandler.post {
                    result.success(mapOf(
                        "success" to false,
                        "error" to "Excepción: ${e.message}"
                    ))
                }
            }
        }.start()
    }

    // =====================================================================
    //  TEST DE MÚLTIPLES INTENTOS
    // =====================================================================

    private fun runReadTest(attempts: Int, result: MethodChannel.Result) {
        Thread {
            try {
                val reader = usbNfcReader
                if (reader == null) {
                    mainHandler.post { result.success(mapOf("success" to false, "error" to "Sin lector USB")) }
                    return@Thread
                }

                // Asegurar conexión abierta
                val device = reader.findDevice()
                if (device == null) {
                    mainHandler.post { result.success(mapOf("success" to false, "error" to "No hay ACR1552U")) }
                    return@Thread
                }

                val usbManager = getSystemService(Context.USB_SERVICE) as UsbManager
                if (!usbManager.hasPermission(device)) {
                    mainHandler.post { result.success(mapOf("success" to false, "error" to "Sin permiso USB")) }
                    return@Thread
                }

                if (!reader.isOpen()) {
                    if (!reader.open(device)) {
                        mainHandler.post { result.success(mapOf("success" to false, "error" to "No se pudo abrir USB")) }
                        return@Thread
                    }
                    reader.powerOnIcc()
                }

                Log.d(TAG, "TEST: Iniciando test de $attempts intentos...")
                val testResults = reader.runReadTest(attempts)
                Log.d(TAG, "TEST: Completado — ${testResults["success_rate"]}")

                mainHandler.post {
                    result.success(mapOf("success" to true, "results" to testResults))
                }
            } catch (e: Exception) {
                Log.e(TAG, "TEST error: ${e.message}")
                mainHandler.post { result.success(mapOf("success" to false, "error" to e.message)) }
            }
        }.start()
    }

    // =====================================================================
    //  TEST DE SECUENCIAS APDU
    // =====================================================================

    private fun testApduSequences(result: MethodChannel.Result) {
        Thread {
            try {
                val reader = usbNfcReader
                if (reader == null) {
                    mainHandler.post { result.success(mapOf("success" to false, "error" to "Sin lector USB")) }
                    return@Thread
                }

                val device = reader.findDevice()
                if (device == null) {
                    mainHandler.post { result.success(mapOf("success" to false, "error" to "No hay ACR1552U")) }
                    return@Thread
                }

                val usbManager = getSystemService(Context.USB_SERVICE) as UsbManager
                if (!usbManager.hasPermission(device)) {
                    mainHandler.post { result.success(mapOf("success" to false, "error" to "Sin permiso USB")) }
                    return@Thread
                }

                if (!reader.isOpen()) {
                    if (!reader.open(device)) {
                        mainHandler.post { result.success(mapOf("success" to false, "error" to "No se pudo abrir USB")) }
                        return@Thread
                    }
                    reader.powerOnIcc()
                }

                Log.d(TAG, "APDU TEST: Iniciando test de secuencias...")
                val testResults = reader.testApduSequences()
                Log.d(TAG, "APDU TEST: Completado")

                mainHandler.post {
                    result.success(mapOf("success" to true, "results" to testResults))
                }
            } catch (e: Exception) {
                Log.e(TAG, "APDU TEST error: ${e.message}")
                mainHandler.post { result.success(mapOf("success" to false, "error" to e.message)) }
            }
        }.start()
    }

    // =====================================================================
    //  MONITOR DE EVENTOS DE TARJETA
    // =====================================================================

    private fun startCardMonitor(result: MethodChannel.Result) {
        val reader = usbNfcReader
        if (reader == null) {
            result.success(mapOf("success" to false, "error" to "Sin lector USB"))
            return
        }

        if (!reader.isOpen()) {
            result.success(mapOf("success" to false, "error" to "Conexión no abierta — ejecutar diagnóstico primero"))
            return
        }

        val started = reader.startCardEventMonitor { event ->
            // Enviar evento a Flutter en tiempo real
            mainHandler.post {
                flutterChannel?.invokeMethod("onCardEvent", event)
            }
        }

        result.success(mapOf("success" to started))
    }

    private fun stopCardMonitor(result: MethodChannel.Result) {
        usbNfcReader?.stopCardEventMonitor()
        result.success(true)
    }

    private fun bytesToHex(bytes: ByteArray): String {
        return bytes.joinToString(":") { String.format("%02X", it) }
    }

    override fun onDestroy() {
        super.onDestroy()
        try {
            unregisterReceiver(usbReceiver)
        } catch (_: Exception) {}
        stopAllNfc()
    }

    companion object {
        private const val TAG = "BipWayNFC"
        private const val ACTION_USB_PERMISSION = "cl.luciano.validador.USB_PERMISSION"
    }
}
