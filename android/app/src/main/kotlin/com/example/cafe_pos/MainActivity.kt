package com.example.cafe_pos

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Sends receipts to a paired Bluetooth printer, see lib/printing/printer_link.dart, and
 * keeps copies of the records in Documents, see lib/api/backup_folder.dart.
 */
class MainActivity : FlutterActivity() {
    private class Problem(message: String) : Exception(message)

    /** One at a time, so two receipts never mix. */
    private val worker = Executors.newSingleThreadExecutor()

    private val files = Executors.newSingleThreadExecutor()

    /** Waiting for the cashier to answer the Bluetooth permission question. */
    private val waiting = mutableListOf<Pair<MethodCall, MethodChannel.Result>>()

    private val saved get() = getSharedPreferences("printer", Context.MODE_PRIVATE)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cafe_pos/printer").setMethodCallHandler { call, result ->
            when (call.method) {
                "chosen" -> {
                    val address = saved.getString("address", null)
                    result.success(address?.let { mapOf("name" to (saved.getString("name", null) ?: it), "address" to it) })
                }
                "choose" -> {
                    saved.edit()
                        .putString("name", call.argument<String>("name"))
                        .putString("address", call.argument<String>("address"))
                        .apply()
                    result.success(null)
                }
                "settings" -> {
                    startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                    result.success(null)
                }
                "paired", "send" -> if (allowed()) run(call, result) else ask(call, result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cafe_pos/backup").setMethodCallHandler { call, result ->
            files.execute {
                try {
                    val copies = Copies(this)
                    val answer: Any? = when (call.method) {
                        "save" -> copies.save(call.argument("name")!!, call.argument("bytes")!!)
                        "names" -> copies.names()
                        else -> { copies.delete(call.arguments()!!); null }
                    }
                    runOnUiThread { result.success(answer) }
                } catch (e: SecurityException) {
                    runOnUiThread {
                        askStorage()
                        result.error("backup", "Allow \"Storage\" for this app, then make a copy again.", null)
                    }
                } catch (e: Exception) {
                    runOnUiThread { result.error("backup", "The copy could not be saved. Check the free space. $e", null) }
                }
            }
        }
    }

    /** Only Android 9 and older need this. */
    private fun askStorage() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), STORAGE)
        }
    }

    override fun onDestroy() {
        // Receipts already handed over still finish.
        worker.shutdown()
        files.shutdown()
        super.onDestroy()
    }

    private fun allowed() = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
        checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED

    private fun ask(call: MethodCall, result: MethodChannel.Result) {
        waiting.add(call to result)
        if (waiting.size == 1 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), PERMISSION)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != PERMISSION) return
        val calls = waiting.toList()
        waiting.clear()
        for ((call, result) in calls) {
            if (allowed()) {
                run(call, result)
            } else {
                result.error("printer", "Allow \"Nearby devices\" for this app in the tablet's settings, then try again.", null)
            }
        }
    }

    private fun run(call: MethodCall, result: MethodChannel.Result) = worker.execute {
        try {
            val answer = if (call.method == "paired") paired() else send(call.argument("address")!!, call.argument("bytes")!!)
            runOnUiThread { result.success(answer) }
        } catch (e: Problem) {
            runOnUiThread { result.error("printer", e.message, null) }
        } catch (e: Exception) {
            runOnUiThread { result.error("printer", "The printer did not work. $e", null) }
        }
    }

    private fun adapter(): BluetoothAdapter {
        val adapter = (getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter
            ?: throw Problem("This tablet has no Bluetooth.")
        if (!adapter.isEnabled) throw Problem("Bluetooth is off. Turn it on, then try again.")
        return adapter
    }

    @SuppressLint("MissingPermission") // Checked before every call.
    private fun paired(): List<Map<String, String>> =
        adapter().bondedDevices.map { mapOf("name" to (it.name ?: it.address), "address" to it.address) }

    private fun send(address: String, bytes: ByteArray): Any? {
        val socket = connect(address)
        try {
            socket.outputStream.write(bytes)
            socket.outputStream.flush()
            // Small printers drop what they have not read yet when the line closes.
            Thread.sleep(400L + bytes.size / 4)
        } catch (e: IOException) {
            throw Problem("The printer stopped in the middle. Check it, then print again.")
        } finally {
            close(socket)
        }
        return null
    }

    /** Tries twice: the first try often fails when the printer was asleep. */
    @SuppressLint("MissingPermission") // Checked before every call.
    private fun connect(address: String): BluetoothSocket {
        val device = adapter().getRemoteDevice(address)
        for (secure in listOf(true, false)) {
            val socket = if (secure) {
                device.createRfcommSocketToServiceRecord(SERIAL)
            } else {
                device.createInsecureRfcommSocketToServiceRecord(SERIAL)
            }
            try {
                socket.connect()
                return socket
            } catch (e: IOException) {
                close(socket)
            }
        }
        throw Problem("Cannot reach the printer. Check that it is on and near the tablet.")
    }

    private fun close(socket: BluetoothSocket) {
        try {
            socket.close()
        } catch (_: IOException) {
        }
    }

    private companion object {
        const val PERMISSION = 5802
        const val STORAGE = 5803

        /** The standard Bluetooth serial port, which receipt printers use. */
        val SERIAL: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    }
}
