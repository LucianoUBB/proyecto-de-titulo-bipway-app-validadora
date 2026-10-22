package cl.luciano.validador

import android.content.Context
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.util.Log

/**
 * USB NFC Reader para ACR1552U IV via USB Host API.
 * Implementa CCID (Chip Card Interface Device) protocol para enviar/recibir APDUs.
 *
 * El ACR1552U IV es un lector CCID que se comunica via USB bulk transfer.
 * Cada APDU se envuelve en un mensaje CCID PC_to_RDR_IccBlock y la respuesta
 * viene como RDR_to_PC_DataBlock.
 */
class UsbNfcReader(private val context: Context) {

    companion object {
        private const val TAG = "UsbNfcReader"

        // ACS Vendor ID
        private const val ACS_VENDOR_ID = 0x072F

        // CCID Message Types
        private const val PC_TO_RDR = 0x6F.toByte()
        private const val RDR_TO_PC_DATA = 0x80.toByte()

        // CCID Commands
        private const val ICC_POWERON = 0x62.toByte()
        private const val XFR_BLOCK = 0x6F.toByte()

        // BipWay AID
        private val BIPWAY_AID = byteArrayOf(
            0xF0.toByte(), 0x01, 0x02, 0x03, 0x04, 0x05, 0x06
        )
    }

    private var usbManager: UsbManager? = null
    private var usbConnection: UsbDeviceConnection? = null
    private var bulkIn: UsbEndpoint? = null
    private var bulkOut: UsbEndpoint? = null
    private var ccidInterface: UsbInterface? = null
    private var sequence = 0
    private var isOpen = false

    /**
     * Buscar el ACR1552U IV conectado via USB.
     */
    fun findDevice(): UsbDevice? {
        usbManager = context.getSystemService(Context.USB_SERVICE) as UsbManager
        val deviceList = usbManager?.deviceList ?: return null

        Log.d(TAG, "USB devices: ${deviceList.size}")
        for ((_, device) in deviceList) {
            Log.d(TAG, "  Device: ${device.deviceName} VID=${device.vendorId} PID=${device.productId}")
        }

        return deviceList.values.firstOrNull { it.vendorId == ACS_VENDOR_ID }
    }

    /**
     * Abrir conexión USB al lector.
     */
    fun open(device: UsbDevice): Boolean {
        usbManager = context.getSystemService(Context.USB_SERVICE) as UsbManager

        // Verificar permiso
        if (!usbManager?.hasPermission(device)!!) {
            Log.e(TAG, "No hay permiso USB. Solicitar al usuario.")
            return false
        }

        usbConnection = usbManager?.openDevice(device)
        if (usbConnection == null) {
            Log.e(TAG, "No se pudo abrir dispositivo USB")
            return false
        }

        // Buscar interfaz CCID (clase 0x0B Smart Card)
        for (i in 0 until device.interfaceCount) {
            val iface = device.getInterface(i)
            Log.d(TAG, "Interface $i: class=${iface.interfaceClass} subclass=${iface.interfaceSubclass}")

            if (iface.interfaceClass == 0x0B || iface.interfaceClass == UsbConstants.USB_CLASS_CSCID) {
                ccidInterface = iface
                break
            }
        }

        // Fallback: usar primera interfaz si no se encontró CCID
        if (ccidInterface == null && device.interfaceCount > 0) {
            ccidInterface = device.getInterface(0)
            Log.w(TAG, "Usando primera interfaz como fallback")
        }

        if (ccidInterface == null) {
            Log.e(TAG, "No se encontró interfaz USB")
            usbConnection?.close()
            return false
        }

        // Encontrar endpoints bulk
        for (i in 0 until ccidInterface!!.endpointCount) {
            val ep = ccidInterface!!.getEndpoint(i)
            if (ep.type == UsbConstants.USB_ENDPOINT_XFER_BULK) {
                if (ep.direction == UsbConstants.USB_DIR_IN) {
                    bulkIn = ep
                    Log.d(TAG, "Bulk IN: maxPacket=${ep.maxPacketSize}")
                } else {
                    bulkOut = ep
                    Log.d(TAG, "Bulk OUT: maxPacket=${ep.maxPacketSize}")
                }
            }
        }

        if (bulkIn == null || bulkOut == null) {
            Log.e(TAG, "No se encontraron endpoints bulk")
            usbConnection?.close()
            return false
        }

        // Claim interface
        val claimed = usbConnection?.claimInterface(ccidInterface!!, true) ?: false
        if (!claimed) {
            Log.e(TAG, "No se pudo claim interface")
            usbConnection?.close()
            return false
        }

        isOpen = true
        Log.d(TAG, "Dispositivo USB abierto correctamente")
        return true
    }

    /**
     * Encender el chip ICC (necesario antes de enviar APDUs).
     */
    fun powerOnIcc(): Boolean {
        // PC_to_RDR_XfrBlock: [0:4]=dwLength [4]=slot [5]=seq [6]=msgType [7:10]=RFU
        val cmd = ByteArray(10)
        cmd[0] = 0x00  // dwLength = 0
        cmd[1] = 0x00
        cmd[2] = 0x00
        cmd[3] = 0x00
        cmd[4] = 0x00  // slot
        cmd[5] = (sequence++ and 0xFF).toByte()
        cmd[6] = ICC_POWERON
        // cmd[7:10] = RFU (3 bytes, auto-zeroed)

        val response = sendCcidCommand(cmd)
        if (response == null) {
            Log.e(TAG, "ICC Power On failed")
            return false
        }

        Log.d(TAG, "ICC Power On OK, ATR: ${bytesToHex(response)}")
        return true
    }

    /**
     * Enviar un APDU via CCID XFR_BLOCK.
     */
    fun transceiveApdu(apdu: ByteArray): ByteArray? {
        // PC_to_RDR_XfrBlock: [0:4]=dwLength [4]=slot [5]=seq [6]=msgType [7:10]=RFU
        val ccidHeader = ByteArray(10)
        ccidHeader[0] = ((apdu.size shr 0) and 0xFF).toByte()
        ccidHeader[1] = ((apdu.size shr 8) and 0xFF).toByte()
        ccidHeader[2] = ((apdu.size shr 16) and 0xFF).toByte()
        ccidHeader[3] = ((apdu.size shr 24) and 0xFF).toByte()
        ccidHeader[4] = 0x00  // slot
        ccidHeader[5] = (sequence++ and 0xFF).toByte()
        ccidHeader[6] = XFR_BLOCK
        // ccidHeader[7:10] = RFU (3 bytes, auto-zeroed)

        val message = ccidHeader + apdu
        Log.d(TAG, "APDU TX: ${bytesToHex(apdu)}")

        val response = sendCcidCommand(message)
        if (response == null) {
            Log.e(TAG, "APDU transceive failed")
            return null
        }

        Log.d(TAG, "APDU RX: ${bytesToHex(response)}")
        return response
    }

    /**
     * Enviar comando CCID y recibir respuesta.
     */
    private fun sendCcidCommand(data: ByteArray): ByteArray? {
        val conn = usbConnection ?: run { Log.e(TAG, "USB no conectado"); return null }
        val bi = bulkIn ?: run { Log.e(TAG, "bulkIn null"); return null }
        val bo = bulkOut ?: run { Log.e(TAG, "bulkOut null"); return null }

        val sent = conn.bulkTransfer(bo, data, data.size, 5000) ?: -1
        if (sent < 0) {
            Log.e(TAG, "USB send failed")
            return null
        }

        val response = ByteArray(512)
        val received = conn.bulkTransfer(bi, response, response.size, 5000) ?: -1
        if (received < 0) {
            Log.e(TAG, "USB receive failed")
            return null
        }

        if (received < 10) {
            Log.e(TAG, "Respuesta CCID muy corta: $received bytes")
            return null
        }

        // Parsear CCID response: RDR_to_PC_DataBlock
        // [0:4]=dwLength [4]=slot [5]=seq [6]=status [7]=msgType [8:10]=RFU [10:]=data
        val respLen = (response[0].toInt() and 0xFF) or
                ((response[1].toInt() and 0xFF) shl 8) or
                ((response[2].toInt() and 0xFF) shl 16) or
                ((response[3].toInt() and 0xFF) shl 24)
        val msgType = response[7].toInt() and 0xFF

        Log.d(TAG, "CCID response: msg=$msgType len=$respLen")

        if (msgType != RDR_TO_PC_DATA.toInt()) {
            Log.e(TAG, "Unexpected CCID msg type: $msgType")
            return null
        }

        return response.copyOfRange(10, minOf(10 + respLen, received))
    }

    /**
     * Leer un tag NFC BipWay (flujo completo: SELECT AID → READ BINARY → GET DATA).
     */
    fun readBipWayTag(): String? {
        if (!isOpen) return null

        // 1. SELECT AID BipWay
        val selectApdu = byteArrayOf(0x00, 0xA4.toByte(), 0x04, 0x00, BIPWAY_AID.size.toByte()) + BIPWAY_AID + 0x00.toByte()
        val selectResp = transceiveApdu(selectApdu) ?: return null

        if (selectResp.size < 2) return null
        val sw1 = selectResp[selectResp.size - 2]
        val sw2 = selectResp[selectResp.size - 1]
        Log.d(TAG, "SELECT AID: SW=${String.format("%02X%02X", sw1, sw2)}")

        if (sw1 != 0x90.toByte() || sw2 != 0x00.toByte()) {
            Log.w(TAG, "AID no seleccionado")
            return null
        }

        // 2. READ BINARY
        val readApdu = byteArrayOf(0x00, 0xB0.toByte(), 0x00, 0x00, 0x00)
        val readResp = transceiveApdu(readApdu)

        if (readResp != null && readResp.size >= 2) {
            val sw1r = readResp[readResp.size - 2]
            val sw2r = readResp[readResp.size - 1]
            if (sw1r == 0x90.toByte() && sw2r == 0x00.toByte()) {
                val data = readResp.copyOf(readResp.size - 2)
                val text = parseNdefText(data)
                if (text != null) return text
            }
        }

        // 3. GET DATA fallback
        val getDataApdu = byteArrayOf(0x80.toByte(), 0xCA.toByte(), 0x00, 0x00, 0x00)
        val getDataResp = transceiveApdu(getDataApdu)

        if (getDataResp != null && getDataResp.size >= 2) {
            val sw1g = getDataResp[getDataResp.size - 2]
            val sw2g = getDataResp[getDataResp.size - 1]
            if (sw1g == 0x90.toByte() && sw2g == 0x00.toByte()) {
                val data = getDataResp.copyOf(getDataResp.size - 2)
                return parseNdefText(data)
            }
        }

        return null
    }

    /**
     * Parsear texto de un record NDEF.
     * Reutiliza la misma lógica que MainActivity.parseNdefText().
     */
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

                // NDEF Text Record: TNF=0x01, type=0x54 ('T')
                if (tnf == 1 && typeLength == 1 && recordType == 0x54.toByte()) {
                    if (payload.size > 3) {
                        val langLen = (payload[0].toInt() and 0x3F)
                        val text = String(payload.copyOfRange(1 + langLen, payload.size), Charsets.UTF_8)
                        Log.d(TAG, "NDEF Text: $text")
                        return text
                    }
                }
            }

            // Fallback: intentar decode UTF-8 directo
            val text = data.decodeToString()
            if (text.contains("BipWay") || text.contains("|")) {
                Log.d(TAG, "Raw text: $text")
                return text
            }
        } catch (e: Exception) {
            Log.e(TAG, "Parse error: ${e.message}")
        }
        return null
    }

    private fun bytesToHex(bytes: ByteArray): String {
        return bytes.joinToString(":") { String.format("%02X", it) }
    }

    // =====================================================================
    //  ESCAPE COMMANDS — Diagnóstico ACR1552U
    // =====================================================================

    /**
     * Enviar un Escape Command vía USB control transfer.
     * Los Escape Commands se envían a través de SCardControl en PC/SC,
     * pero vía USB se usan control transfers al endpoint de control (0).
     *
     * @param escapeCmd El comando Escape completo (ej: E0 00 00 35 00)
     * @return Respuesta del lector (sin el header E1 00 00 00) o null si falla
     */
    fun sendEscapeCommand(escapeCmd: ByteArray): ByteArray? {
        val conn = usbConnection ?: run {
            Log.e(TAG, "Escape: USB no conectado")
            return null
        }

        Log.d(TAG, "Escape CMD: ${bytesToHex(escapeCmd)}")

        // USB Control Transfer para SCardControl:
        // bmRequestType = 0x40 (host-to-device, class, interface)
        // bRequest = 0x00
        // wValue = 0x0000
        // wIndex = 0x0000
        // SCARD_CTL_CODE(3500) = 0x420000 + 3500*4 = 0x423714
        val requestType = 0x40.toByte()  // host-to-device, class, interface
        val request = 0x00.toByte()
        val value = 0x0000
        val index = 0x0000
        val timeoutMs = 5000

        val sent = conn.controlTransfer(
            requestType.toInt(), request.toInt(), value, index,
            escapeCmd, escapeCmd.size, timeoutMs
        )

        if (sent < 0) {
            Log.e(TAG, "Escape: controlTransfer send failed ($sent)")
            return null
        }

        Log.d(TAG, "Escape: sent $sent bytes, reading response...")

        // Leer respuesta del bulk IN endpoint
        val response = ByteArray(512)
        val received = conn.bulkTransfer(bulkIn, response, response.size, timeoutMs) ?: -1
        if (received < 0) {
            Log.e(TAG, "Escape: bulk read failed ($received)")
            return null
        }

        Log.d(TAG, "Escape RX raw (${received}b): ${bytesToHex(response.copyOf(received))}")

        // La respuesta del escape command viene como un mensaje CCID
        // RDR_to_PC_DataBlock: [0:4]=dwLength [4]=slot [5]=seq [6]=status [7]=msgType [8:10]=RFU [10:]=data
        if (received >= 10) {
            val respLen = (response[0].toInt() and 0xFF) or
                    ((response[1].toInt() and 0xFF) shl 8) or
                    ((response[2].toInt() and 0xFF) shl 16) or
                    ((response[3].toInt() and 0xFF) shl 24)
            val msgType = response[7].toInt() and 0xFF
            Log.d(TAG, "Escape CCID: msgType=0x${String.format("%02X", msgType)} respLen=$respLen")

            if (respLen > 0 && received >= 10 + respLen) {
                val data = response.copyOfRange(10, 10 + respLen)
                Log.d(TAG, "Escape DATA: ${bytesToHex(data)}")
                return data
            }
        }

        // Fallback: devolver todo después del header CCID
        if (received > 10) {
            return response.copyOfRange(10, received)
        }

        return response.copyOf(received)
    }

    /**
     * Enviar un Escape Command y devolver la respuesta completa incluyendo el header.
     * Útil para diagnóstico donde necesitamos ver todo.
     */
    fun sendEscapeCommandRaw(escapeCmd: ByteArray): ByteArray? {
        val conn = usbConnection ?: return null

        val requestType = 0x40.toByte()
        val request = 0x00.toByte()

        val sent = conn.controlTransfer(
            requestType.toInt(), request.toInt(), 0x0000, 0x0000,
            escapeCmd, escapeCmd.size, 5000
        )

        if (sent < 0) {
            Log.e(TAG, "EscapeRaw: controlTransfer failed ($sent)")
            return null
        }

        val response = ByteArray(512)
        val received = conn.bulkTransfer(bulkIn, response, response.size, 5000) ?: -1
        if (received < 0) {
            Log.e(TAG, "EscapeRaw: bulk read failed ($received)")
            return null
        }

        return response.copyOf(received)
    }

    // =====================================================================
    //  COMANDOS DE DIAGNÓSTICO ESPECÍFICOS
    // =====================================================================

    /** Read PICC Type: tipo de tarjeta detectada + status */
    fun readPiccType(): ByteArray? {
        return sendEscapeCommand(byteArrayOf(0xE0.toByte(), 0x00, 0x00, 0x35, 0x00))
    }

    /** Get PCD/PICC Status: estado RF y PICC */
    fun getPcdPiccStatus(): ByteArray? {
        return sendEscapeCommand(byteArrayOf(0xE0.toByte(), 0x00, 0x00, 0x25, 0x00))
    }

    /** Get Firmware Version */
    fun getFirmwareVersion(): String? {
        val resp = sendEscapeCommand(byteArrayOf(0xE0.toByte(), 0x00, 0x00, 0x18, 0x00))
        return resp?.let { String(it, Charsets.US_ASCII) }
    }

    /** Get Polling/ATR Option */
    fun getPollingOption(): ByteArray? {
        return sendEscapeCommand(byteArrayOf(0xE0.toByte(), 0x00, 0x00, 0x23, 0x00))
    }

    /** Get PICC Polling Type — qué tecnologías están habilitadas */
    fun getPiccPollingType(): ByteArray? {
        return sendEscapeCommand(byteArrayOf(0xE0.toByte(), 0x00, 0x01, 0x20, 0x00))
    }

    /** Get RF Power Setting */
    fun getRfPower(): ByteArray? {
        return sendEscapeCommand(byteArrayOf(0xE0.toByte(), 0x00, 0x00, 0x50, 0x00))
    }

    /**
     * Ejecutar diagnóstico completo del ACR1552U.
     * Devuelve un mapa con todos los resultados para loguear/mostrar.
     */
    fun runDiagnostics(): Map<String, String> {
        val results = mutableMapOf<String, String>()

        // Firmware
        val fw = getFirmwareVersion()
        results["firmware"] = fw ?: "ERROR"

        // PICC Type
        val picc = readPiccType()
        if (picc != null && picc.size >= 2) {
            val type = picc[0].toInt() and 0xFF
            val status = picc[1].toInt() and 0xFF
            val typeName = when (type) {
                0xCC -> "No PICC"
                0x04 -> "Topaz"
                0x10 -> "MIFARE"
                0x11 -> "FeliCa"
                0x20 -> "ISO 14443-4 Type A (HCE)"
                0x23 -> "ISO 14443-4 Type B"
                0x25 -> "Innovatron"
                0x28 -> "SRIX"
                0x30 -> "PicoPass"
                0xFF -> "Other/Unknown"
                else -> "Unknown(0x${String.format("%02X", type)})"
            }
            val statusName = when (status) {
                0x00 -> "RF Off"
                0x01 -> "No PICC"
                0x02 -> "PICC Ready"
                0x03 -> "PICC Selected/Activated"
                0xFF -> "Error"
                else -> "Unknown(0x${String.format("%02X", status)})"
            }
            results["picc_type"] = "$typeName (0x${String.format("%02X", type)})"
            results["picc_status"] = "$statusName (0x${String.format("%02X", status)})"
        } else {
            results["picc_type"] = "ERROR — no response"
            results["picc_status"] = "N/A"
        }

        // PCD/PICC Status
        val pcd = getPcdPiccStatus()
        if (pcd != null && pcd.size >= 2) {
            val pcdStatus = pcd[0].toInt() and 0xFF
            results["pcd_picc_status"] = "0x${String.format("%02X", pcdStatus)}"
        } else {
            results["pcd_picc_status"] = "ERROR"
        }

        // Polling Option
        val polling = getPollingOption()
        if (polling != null && polling.size >= 1) {
            val opt = polling[0].toInt() and 0xFF
            results["polling_option"] = "0x${String.format("%02X", opt)}"
        } else {
            results["polling_option"] = "ERROR"
        }

        // PICC Polling Type
        val pollType = getPiccPollingType()
        if (pollType != null && pollType.size >= 2) {
            val byte1 = pollType[0].toInt() and 0xFF
            val byte0 = pollType[1].toInt() and 0xFF
            val techs = mutableListOf<String>()
            if (byte1 and 0x01 != 0) techs.add("ISO14443A")
            if (byte1 and 0x02 != 0) techs.add("ISO14443B")
            if (byte1 and 0x04 != 0) techs.add("FeliCa")
            if (byte1 and 0x10 != 0) techs.add("Topaz")
            if (byte1 and 0x20 != 0) techs.add("Innovatron")
            if (byte1 and 0x40 != 0) techs.add("SRI/SRIX")
            if (byte0 and 0x01 != 0) techs.add("Picopass(B)")
            if (byte0 and 0x04 != 0) techs.add("ISO15693")
            if (byte0 and 0x08 != 0) techs.add("CTS")
            results["polling_techs"] = techs.joinToString(", ")
        } else {
            results["polling_techs"] = "ERROR"
        }

        // RF Power
        val rfPower = getRfPower()
        if (rfPower != null && rfPower.size >= 1) {
            val power = rfPower[0].toInt() and 0xFF
            val powerPct = when (power) {
                0x00 -> "Auto"
                0x01 -> "20%"
                0x02 -> "40%"
                0x03 -> "60%"
                0x04 -> "80%"
                0x05 -> "100%"
                else -> "0x${String.format("%02X", power)}"
            }
            results["rf_power"] = powerPct
        } else {
            results["rf_power"] = "ERROR"
        }

        return results
    }

    // =====================================================================
    //  TESTING ROBUSTO — Detección de irregularidades
    // =====================================================================

    private val diagnosticLog = mutableListOf<String>()

    private fun logDiagnostic(message: String) {
        val timestamp = java.text.SimpleDateFormat("HH:mm:ss.SSS", java.util.Locale.US).format(java.util.Date())
        val entry = "[$timestamp] $message"
        diagnosticLog.add(entry)
        Log.d(TAG, "DIAG: $message")
    }

    fun clearDiagnosticLog() {
        diagnosticLog.clear()
    }

    fun getDiagnosticLog(): String {
        return diagnosticLog.joinToString("\n")
    }

    /**
     * Test de múltiples intentos de lectura.
     * Intenta leer el tag HCE N veces y reporta estadísticas.
     */
    fun runReadTest(attempts: Int = 10): Map<String, String> {
        val results = mutableMapOf<String, String>()
        var successes = 0
        var failures = 0
        var totalTime = 0L
        val failureDetails = mutableListOf<String>()
        val successTimes = mutableListOf<Long>()

        logDiagnostic("=== TEST DE LECTURA MÚLTIPLE ($attempts intentos) ===")

        for (i in 1..attempts) {
            val startTime = System.currentTimeMillis()
            try {
                val text = readBipWayTag()
                val elapsed = System.currentTimeMillis() - startTime
                totalTime += elapsed

                if (text != null) {
                    successes++
                    successTimes.add(elapsed)
                    logDiagnostic("  Intento $i: ÉXITO ($elapsed ms) → $text")
                } else {
                    failures++
                    failureDetails.add("Intento $i: sin respuesta ($elapsed ms)")
                    logDiagnostic("  Intento $i: FALLO ($elapsed ms) — sin respuesta")
                }
            } catch (e: Exception) {
                val elapsed = System.currentTimeMillis() - startTime
                failures++
                failureDetails.add("Intento $i: excepción — ${e.message}")
                logDiagnostic("  Intento $i: ERROR ($elapsed ms) — ${e.message}")
            }

            // Pequeña pausa entre intentos
            Thread.sleep(200)
        }

        val successRate = if (attempts > 0) (successes * 100 / attempts) else 0
        val avgTime = if (successTimes.isNotEmpty()) successTimes.average().toLong() else 0

        results["attempts"] = attempts.toString()
        results["successes"] = successes.toString()
        results["failures"] = failures.toString()
        results["success_rate"] = "$successRate%"
        results["avg_time_ms"] = "${avgTime}ms"
        results["total_time_ms"] = "${totalTime}ms"
        if (failureDetails.isNotEmpty()) {
            results["failure_details"] = failureDetails.joinToString("; ")
        }

        logStatistic("LECTURA: $successes/$attempts éxitos ($successRate%), tiempo promedio: ${avgTime}ms")

        return results
    }

    /**
     * Test de diferentes secuencias APDU.
     * Prueba qué combinaciones de comandos funcionan con el tag actual.
     */
    fun testApduSequences(): Map<String, String> {
        val results = mutableMapOf<String, String>()

        logDiagnostic("=== TEST DE SECUENCIAS APDU ===")

        // Test 1: Solo SELECT AID
        logDiagnostic("Test 1: SELECT AID solo")
        val selectApdu = byteArrayOf(0x00, 0xA4.toByte(), 0x04, 0x00, BIPWAY_AID.size.toByte()) + BIPWAY_AID + 0x00.toByte()
        val selectResp = transceiveApdu(selectApdu)
        val selectSw = getStatusCode(selectResp)
        results["select_aid"] = selectSw
        logDiagnostic("  → SW: $selectSw")

        // Esperar un momento
        Thread.sleep(100)

        // Test 2: SELECT AID + READ BINARY
        logDiagnostic("Test 2: SELECT AID + READ BINARY")
        val selectResp2 = transceiveApdu(selectApdu)
        val selectSw2 = getStatusCode(selectResp2)
        if (selectSw2 == "9000") {
            val readApdu = byteArrayOf(0x00, 0xB0.toByte(), 0x00, 0x00, 0x00)
            val readResp = transceiveApdu(readApdu)
            val readSw = getStatusCode(readResp)
            results["read_binary"] = readSw
            if (readSw == "9000" && readResp != null) {
                val data = readResp.copyOf(readResp.size - 2)
                results["read_data_hex"] = bytesToHex(data)
                results["read_data_len"] = "${data.size} bytes"
            }
            logDiagnostic("  → SW: $readSw")
        } else {
            results["read_binary"] = "SKIP (SELECT falló: $selectSw2)"
            logDiagnostic("  → SKIP (SELECT falló: $selectSw2)")
        }

        Thread.sleep(100)

        // Test 3: SELECT AID + GET DATA
        logDiagnostic("Test 3: SELECT AID + GET DATA")
        val selectResp3 = transceiveApdu(selectApdu)
        val selectSw3 = getStatusCode(selectResp3)
        if (selectSw3 == "9000") {
            val getDataApdu = byteArrayOf(0x80.toByte(), 0xCA.toByte(), 0x00, 0x00, 0x00)
            val getDataResp = transceiveApdu(getDataApdu)
            val getDataSw = getStatusCode(getDataResp)
            results["get_data"] = getDataSw
            if (getDataSw == "9000" && getDataResp != null) {
                val data = getDataResp.copyOf(getDataResp.size - 2)
                results["getdata_hex"] = bytesToHex(data)
                results["getdata_len"] = "${data.size} bytes"
            }
            logDiagnostic("  → SW: $getDataSw")
        } else {
            results["get_data"] = "SKIP (SELECT falló: $selectSw3)"
            logDiagnostic("  → SKIP (SELECT falló: $selectSw3)")
        }

        Thread.sleep(100)

        // Test 4: GET DATA sin SELECT (¿responde directamente?)
        logDiagnostic("Test 4: GET DATA sin SELECT previo")
        val getDataDirect = byteArrayOf(0x80.toByte(), 0xCA.toByte(), 0x00, 0x00, 0x00)
        val getDataDirectResp = transceiveApdu(getDataDirect)
        val getDataDirectSw = getStatusCode(getDataDirectResp)
        results["getdata_direct"] = getDataDirectSw
        logDiagnostic("  → SW: $getDataDirectSw")

        Thread.sleep(100)

        // Test 5: SELECT AID + READ BINARY (3 intentos para detectar intermitencia)
        logDiagnostic("Test 5: SELECT+READ × 3 (test de intermitencia)")
        var readOk = 0
        var readFail = 0
        for (t in 1..3) {
            val sr = transceiveApdu(selectApdu)
            if (getStatusCode(sr) == "9000") {
                val rr = transceiveApdu(byteArrayOf(0x00, 0xB0.toByte(), 0x00, 0x00, 0x00))
                if (getStatusCode(rr) == "9000") {
                    readOk++
                    logDiagnostic("  Intento $t: OK")
                } else {
                    readFail++
                    logDiagnostic("  Intento $t: READ falló (${getStatusCode(rr)})")
                }
            } else {
                readFail++
                logDiagnostic("  Intento $t: SELECT falló (${getStatusCode(sr)})")
            }
            Thread.sleep(150)
        }
        results["intermitence_test"] = "$readOk/3 OK, $readFail/3 fallos"

        logStatistic("APDU: SELECT=$selectSw2, READ=$selectSw2→${results["read_binary"]}, GETDATA=$selectSw3→${results["get_data"]}, DIRECT=${results["getdata_direct"]}, INTERMITTENCE=${results["intermitence_test"]}")

        return results
    }

    private fun getStatusCode(response: ByteArray?): String {
        if (response == null || response.size < 2) return "NO_RESPONSE"
        val sw1 = response[response.size - 2].toInt() and 0xFF
        val sw2 = response[response.size - 1].toInt() and 0xFF
        return String.format("%02X%02X", sw1, sw2)
    }

    private fun logStatistic(message: String) {
        logDiagnostic(">>> $message")
    }

    /**
     * Monitor de eventos de tarjeta en tiempo real.
     * Lee el interrupt endpoint y detecta presencia/ausencia de tarjeta.
     *
     * @param onEvent Callback con cada evento: "CARD_DETECTED", "CARD_REMOVED", "ERROR:..."
     * @return true si el monitor inició correctamente
     */
    fun startCardEventMonitor(onEvent: (String) -> Unit): Boolean {
        val conn = usbConnection ?: return false

        // Buscar interrupt endpoint
        var interruptIn: UsbEndpoint? = null
        for (i in 0 until ccidInterface!!.endpointCount) {
            val ep = ccidInterface!!.getEndpoint(i)
            if (ep.type == 3 /* USB_ENDPOINT_XFER_INTERRUPT */ && ep.direction == UsbConstants.USB_DIR_IN) {
                interruptIn = ep
                break
            }
        }

        if (interruptIn == null) {
            logDiagnostic("Monitor: No se encontró interrupt endpoint")
            return false
        }

        logDiagnostic("Monitor: Interrupt endpoint encontrado (${interruptIn.maxPacketSize}B), iniciando monitoreo...")

        cardMonitorActive = true
        cardMonitorThread = Thread {
            val buffer = ByteArray(interruptIn.maxPacketSize)
            while (cardMonitorActive) {
                try {
                    val received = conn.bulkTransfer(interruptIn, buffer, buffer.size, 1000)
                    if (received > 0) {
                        val data = buffer.copyOf(received)
                        val hex = bytesToHex(data)
                        logDiagnostic("Monitor EVENT: $hex ($received bytes)")

                        // Interpretar evento del interrupt endpoint
                        // ACR1552U envía notificaciones de estado de tarjeta
                        when {
                            data.size >= 1 && (data[0].toInt() and 0xFF) == 0x00 -> {
                                // Slot status change
                                if (data.size >= 2) {
                                    val slotStatus = data[1].toInt() and 0xFF
                                    if (slotStatus and 0x02 != 0) {
                                        onEvent("CARD_DETECTED")
                                        logDiagnostic("  → TARJETA DETECTADA")
                                    }
                                    if (slotStatus and 0x04 != 0) {
                                        onEvent("CARD_REMOVED")
                                        logDiagnostic("  → TARJETA RETIRADA")
                                    }
                                }
                            }
                            data.size >= 2 && (data[0].toInt() and 0xFF) == 0x50 -> {
                                // ACR1552U notification (0x50 = card presence)
                                val notifyType = data[1].toInt() and 0xFF
                                when (notifyType) {
                                    0x00 -> {
                                        onEvent("CARD_ABSENT")
                                        logDiagnostic("  → SIN TARJETA")
                                    }
                                    0x01 -> {
                                        onEvent("CARD_PRESENT")
                                        logDiagnostic("  → TARJETA PRESENTE")
                                    }
                                    0x02 -> {
                                        onEvent("CARD_POWERED")
                                        logDiagnostic("  → TARJETA ENCENDIDA")
                                    }
                                    0x03 -> {
                                        onEvent("CARD_SPECIFIC")
                                        logDiagnostic("  → TARJETA ESPECÍFICA")
                                    }
                                }
                            }
                            else -> {
                                onEvent("UNKNOWN:$hex")
                                logDiagnostic("  → EVENTO DESCONOCIDO: $hex")
                            }
                        }
                    } else if (received == 0) {
                        // Timeout — normal, seguir monitoreando
                    } else {
                        // Error
                        if (cardMonitorActive) {
                            logDiagnostic("Monitor: error en lectura ($received)")
                        }
                    }
                } catch (e: Exception) {
                    if (cardMonitorActive) {
                        logDiagnostic("Monitor: excepción — ${e.message}")
                    }
                }
            }
            logDiagnostic("Monitor: thread terminado")
        }
        cardMonitorThread?.start()
        return true
    }

    /**
     * Detener el monitor de eventos de tarjeta.
     */
    fun stopCardEventMonitor() {
        cardMonitorActive = false
        cardMonitorThread?.interrupt()
        cardMonitorThread = null
        logDiagnostic("Monitor: detenido")
    }

    private var cardMonitorActive = false
    private var cardMonitorThread: Thread? = null

    fun isOpen(): Boolean {
        return isOpen
    }

    fun isAvailable(): Boolean {
        return findDevice() != null
    }

    fun close() {
        isOpen = false
        if (ccidInterface != null) {
            usbConnection?.releaseInterface(ccidInterface)
        }
        usbConnection?.close()
        usbConnection = null
        bulkIn = null
        bulkOut = null
        Log.d(TAG, "Conexión USB cerrada")
    }
}
