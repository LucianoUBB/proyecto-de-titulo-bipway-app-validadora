package cl.luciano.validador

import android.app.PendingIntent
import android.content.Intent
import android.nfc.NfcAdapter
import android.nfc.Tag
import android.nfc.tech.IsoDep
import android.os.Build
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * MainActivity del validador con lector HCE siempre activo.
 * Cuando hay jornada activa, el lector NFC está permanentemente encendido.
 */
class MainActivity : FlutterActivity() {
    private val CHANNEL_READER = "cl.luciano.validador/nfc_hce_reader"

    private val BIPWAY_AID = byteArrayOf(
        0xF0.toByte(), 0x01, 0x02, 0x03, 0x04, 0x05, 0x06
    )

    private var flutterChannel: MethodChannel? = null
    private var readerActive = false
    private var nfcAdapter: NfcAdapter? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        flutterChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_READER)
        flutterChannel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "startReading" -> {
                    startNfcReader()
                    result.success(true)
                }
                "stopReading" -> {
                    stopNfcReader()
                    result.success(true)
                }
                "canReadHce" -> {
                    result.success(nfcAdapter != null)
                }
                else -> result.notImplemented()
            }
        }
    }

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
        Log.d(TAG, "NFC Reader activado y persistente")
    }

    private fun stopNfcReader() {
        nfcAdapter?.disableReaderMode(this)
        readerActive = false
        Log.d(TAG, "NFC Reader desactivado")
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
        val cmd = ByteArray(5 + aid.size)
        cmd[0] = 0x00.toByte()
        cmd[1] = 0xA4.toByte()
        cmd[2] = 0x04.toByte()
        cmd[3] = 0x00.toByte()
        cmd[4] = aid.size.toByte()
        System.arraycopy(aid, 0, cmd, 5, aid.size)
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

    private fun bytesToHex(bytes: ByteArray): String {
        return bytes.joinToString(":") { String.format("%02X", it) }
    }

    companion object {
        private const val TAG = "BipWayNFC"
    }
}
