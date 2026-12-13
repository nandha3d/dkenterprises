package `in`.animazon.dkenterprises.dk_track_mobile

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.print.PrintAttributes
import android.print.PrintManager
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.dkenterprises/thermal_printer"
        private const val ACTION_USB_PERMISSION = "in.animazon.dkenterprises.USB_PERMISSION"
        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    }

    private val printExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var activePrintWebView: WebView? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "listBluetoothPrinters" -> handleListBluetoothPrinters(result)
                    "printBluetoothBytes" -> {
                        val address = call.argument<String>("address")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (address.isNullOrBlank() || bytes == null) {
                            result.error("INVALID_ARGS", "Printer address and byte payload are required.", null)
                        } else {
                            handlePrintBluetoothBytes(address, bytes, result)
                        }
                    }
                    "listUsbPrinters" -> handleListUsbPrinters(result)
                    "printUsbBytes" -> {
                        val deviceName = call.argument<String>("deviceName")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null) {
                            result.error("INVALID_ARGS", "USB print payload bytes are required.", null)
                        } else {
                            handlePrintUsbBytes(deviceName, bytes, result)
                        }
                    }
                    "printSystemHtml" -> {
                        val jobName = call.argument<String>("jobName") ?: "DK Receipt"
                        val html = call.argument<String>("html")
                        val format = call.argument<String>("format") ?: "80mm"
                        if (html.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "HTML receipt payload is required.", null)
                        } else {
                            handlePrintSystemHtml(jobName, html, format, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun hasBluetoothConnectPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleListBluetoothPrinters(result: MethodChannel.Result) {
        if (!hasBluetoothConnectPermission()) {
            result.error("BT_PERMISSION", "Bluetooth permission is required to list paired printers.", null)
            return
        }
        val btManager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter = btManager?.adapter
        if (adapter == null) {
            result.error("BT_UNSUPPORTED", "This device does not support Bluetooth.", null)
            return
        }
        if (!adapter.isEnabled) {
            result.error("BT_DISABLED", "Bluetooth is turned off. Enable Bluetooth and pair your printer.", null)
            return
        }
        val devices = adapter.bondedDevices.orEmpty().map { dev ->
            mapOf(
                "name" to (dev.name?.takeIf { it.isNotBlank() } ?: dev.address),
                "address" to dev.address,
            )
        }
        result.success(devices)
    }

    @SuppressLint("MissingPermission")
    private fun handlePrintBluetoothBytes(
        address: String,
        bytes: ByteArray,
        result: MethodChannel.Result,
    ) {
        if (!hasBluetoothConnectPermission()) {
            result.error("BT_PERMISSION", "Bluetooth permission is required to print.", null)
            return
        }
        val btManager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter = btManager?.adapter
        if (adapter == null || !adapter.isEnabled) {
            result.error("BT_DISABLED", "Bluetooth is disabled or unavailable.", null)
            return
        }

        printExecutor.execute {
            var socket: BluetoothSocket? = null
            try {
                if (adapter.isDiscovering) {
                    adapter.cancelDiscovery()
                }
                val device = adapter.getRemoteDevice(address)
                socket = try {
                    device.createRfcommSocketToServiceRecord(SPP_UUID).also { it.connect() }
                } catch (_: IOException) {
                    device.createInsecureRfcommSocketToServiceRecord(SPP_UUID).also { it.connect() }
                }

                val out = socket.outputStream
                var offset = 0
                val chunkSize = 1024
                while (offset < bytes.size) {
                    val len = minOf(chunkSize, bytes.size - offset)
                    out.write(bytes, offset, len)
                    offset += len
                }
                out.flush()
                Thread.sleep(150)
                mainHandler.post { result.success(true) }
            } catch (e: Exception) {
                val msg = e.message ?: "Bluetooth socket write failed."
                mainHandler.post {
                    result.error("BT_PRINT_FAILED", "Could not print to Bluetooth device: $msg", null)
                }
            } finally {
                try {
                    socket?.close()
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun findPrinterEndpoint(device: UsbDevice): Pair<UsbInterface, UsbEndpoint>? {
        for (i in 0 until device.interfaceCount) {
            val usbInterface = device.getInterface(i)
            val isPrinterClass = usbInterface.interfaceClass == UsbConstants.USB_CLASS_PRINTER
            var fallbackBulkOut: UsbEndpoint? = null
            for (j in 0 until usbInterface.endpointCount) {
                val ep = usbInterface.getEndpoint(j)
                val isBulkOut =
                    ep.type == UsbConstants.USB_ENDPOINT_XFER_BULK && ep.direction == UsbConstants.USB_DIR_OUT
                if (isBulkOut) {
                    if (isPrinterClass) {
                        return Pair(usbInterface, ep)
                    }
                    if (fallbackBulkOut == null) {
                        fallbackBulkOut = ep
                    }
                }
            }
            if (isPrinterClass && fallbackBulkOut != null) {
                return Pair(usbInterface, fallbackBulkOut)
            }
            if (fallbackBulkOut != null) {
                return Pair(usbInterface, fallbackBulkOut)
            }
        }
        return null
    }

    private fun handleListUsbPrinters(result: MethodChannel.Result) {
        val usbManager = getSystemService(Context.USB_SERVICE) as? UsbManager
        if (usbManager == null) {
            result.error("USB_UNSUPPORTED", "USB Host service is unavailable on this device.", null)
            return
        }
        val printers = usbManager.deviceList.values.mapNotNull { device ->
            if (findPrinterEndpoint(device) == null) return@mapNotNull null
            mapOf(
                "deviceName" to device.deviceName,
                "productName" to (device.productName ?: "USB Thermal Printer (${device.vendorId}:${device.productId})"),
                "vendorId" to device.vendorId,
                "productId" to device.productId,
                "hasPermission" to usbManager.hasPermission(device),
            )
        }
        result.success(printers)
    }

    private fun handlePrintUsbBytes(
        deviceName: String?,
        bytes: ByteArray,
        result: MethodChannel.Result,
    ) {
        val usbManager = getSystemService(Context.USB_SERVICE) as? UsbManager
        if (usbManager == null) {
            result.error("USB_UNSUPPORTED", "USB Host service is unavailable on this device.", null)
            return
        }

        val candidates = usbManager.deviceList.values.filter { findPrinterEndpoint(it) != null }
        val device = if (!deviceName.isNullOrBlank()) {
            candidates.firstOrNull { it.deviceName == deviceName }
        } else {
            candidates.firstOrNull()
        }

        if (device == null) {
            result.error("USB_NO_PRINTER", "No USB printer detected. Connect an OTG thermal printer or select Bluetooth / System Print.", null)
            return
        }

        if (!usbManager.hasPermission(device)) {
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val intent = Intent(ACTION_USB_PERMISSION).setPackage(packageName)
            val pi = PendingIntent.getBroadcast(this, 0, intent, flags)
            usbManager.requestPermission(device, pi)
            result.error(
                "USB_PERMISSION_REQUESTED",
                "Grant USB printer permission in the Android prompt and tap Print again.",
                null,
            )
            return
        }

        val target = findPrinterEndpoint(device)
        if (target == null) {
            result.error("USB_NO_ENDPOINT", "USB device has no bulk OUT printer endpoint.", null)
            return
        }

        printExecutor.execute {
            val (usbInterface, endpoint) = target
            val connection = usbManager.openDevice(device)
            if (connection == null) {
                mainHandler.post {
                    result.error("USB_OPEN_FAILED", "Could not open connection to USB printer.", null)
                }
                return@execute
            }
            var claimed = false
            try {
                claimed = connection.claimInterface(usbInterface, true)
                if (!claimed) {
                    mainHandler.post {
                        result.error("USB_CLAIM_FAILED", "Could not claim USB printer interface.", null)
                    }
                    return@execute
                }
                var offset = 0
                val chunkSize = 4096
                while (offset < bytes.size) {
                    val len = minOf(chunkSize, bytes.size - offset)
                    val slice = bytes.copyOfRange(offset, offset + len)
                    val transferred = connection.bulkTransfer(endpoint, slice, len, 4000)
                    if (transferred < 0) {
                        throw IOException("USB bulkTransfer failed at offset $offset")
                    }
                    offset += len
                }
                mainHandler.post { result.success(true) }
            } catch (e: Exception) {
                val msg = e.message ?: "USB transfer failed."
                mainHandler.post {
                    result.error("USB_PRINT_FAILED", "USB print failed: $msg", null)
                }
            } finally {
                if (claimed) {
                    try {
                        connection.releaseInterface(usbInterface)
                    } catch (_: Exception) {
                    }
                }
                connection.close()
            }
        }
    }

    private fun handlePrintSystemHtml(
        jobName: String,
        html: String,
        format: String,
        result: MethodChannel.Result,
    ) {
        mainHandler.post {
            try {
                val webView = WebView(this)
                activePrintWebView = webView
                webView.webViewClient = object : WebViewClient() {
                    override fun shouldOverrideUrlLoading(
                        view: WebView?,
                        request: WebResourceRequest?,
                    ): Boolean = false

                    override fun onPageFinished(view: WebView?, url: String?) {
                        val printManager = getSystemService(Context.PRINT_SERVICE) as? PrintManager
                        if (printManager == null || view == null) {
                            result.error("PRINT_UNAVAILABLE", "Android PrintManager unavailable.", null)
                            activePrintWebView = null
                            return
                        }
                        val normalizedFormat = format.trim().lowercase()
                        val mediaSize = when (normalizedFormat) {
                            "58mm" -> PrintAttributes.MediaSize("ROLL_58MM", "58mm Thermal Roll", 2283, 11811)
                            "a4" -> PrintAttributes.MediaSize.ISO_A4
                            else -> PrintAttributes.MediaSize("ROLL_80MM", "80mm Thermal Roll", 3150, 11811)
                        }
                        val attrsBuilder = PrintAttributes.Builder()
                            .setMediaSize(mediaSize)
                            .setMinMargins(PrintAttributes.Margins.NO_MARGINS)
                        val adapter = view.createPrintDocumentAdapter(jobName)
                        printManager.print(jobName, adapter, attrsBuilder.build())
                        result.success(true)
                        mainHandler.postDelayed({ activePrintWebView = null }, 3000)
                    }
                }
                webView.loadDataWithBaseURL(null, html, "text/html", "UTF-8", null)
            } catch (e: Exception) {
                activePrintWebView = null
                result.error("SYSTEM_PRINT_FAILED", e.message ?: "System print failed.", null)
            }
        }
    }
}
