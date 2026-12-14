package com.carriez.flutter_hbb

import android.hardware.input.InputManager
import android.view.InputDevice
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

internal class SessionPeripherals(
    private val manager: InputManager,
    messenger: BinaryMessenger
) : EventChannel.StreamHandler, InputManager.InputDeviceListener {
    private val channel = EventChannel(messenger, "me.aluvien.miaodesk/session-peripherals")
    private var events: EventChannel.EventSink? = null

    init {
        channel.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        this.events = events
        manager.registerInputDeviceListener(this, null)
        report()
    }

    override fun onCancel(arguments: Any?) {
        manager.unregisterInputDeviceListener(this)
        events = null
    }

    fun close() {
        onCancel(null)
        channel.setStreamHandler(null)
    }

    override fun onInputDeviceAdded(deviceId: Int) = report()
    override fun onInputDeviceRemoved(deviceId: Int) = report()
    override fun onInputDeviceChanged(deviceId: Int) = report()

    private fun report() {
        val sink = events ?: return
        var keyboard = false
        var mouse = false
        for (id in manager.inputDeviceIds) {
            val device = manager.getInputDevice(id) ?: continue
            if (device.isVirtual) continue
            if (device.supportsSource(InputDevice.SOURCE_KEYBOARD) &&
                device.keyboardType == InputDevice.KEYBOARD_TYPE_ALPHABETIC) keyboard = true
            if (device.supportsSource(InputDevice.SOURCE_MOUSE) ||
                device.supportsSource(InputDevice.SOURCE_TOUCHPAD)) mouse = true
        }
        sink.success(mapOf("keyboard" to keyboard, "mouse" to mouse))
    }
}
