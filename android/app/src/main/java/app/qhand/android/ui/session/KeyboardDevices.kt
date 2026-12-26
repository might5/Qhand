package app.qhand.android.ui.session

import android.view.InputDevice
import android.view.KeyEvent

/**
 * 「这个按键是不是一把外接键盘发出来的」——电视上专用于区分键盘和遥控器。
 *
 * 不能只看 [KeyEvent.getDevice] 的 keyboardType：
 * `KeyEvent.device.keyboardType` 给的是 [InputDevice] 的那一套常量
 * （KEYBOARD_TYPE_NONE 0 / NON_ALPHABETIC 1 / ALPHABETIC 2），
 * 和 `Configuration.KEYBOARD_*`（NOKEYS 0 / QWERTY 1 / 12KEY 2）**不是同一套**。
 * 拿 Configuration 的常量去比，一把 2.4G 键鼠（键盘类型 ALPHABETIC，值 2）会被当成
 * 12 键遥控器：电视上按键全落回本机——Esc 落到返回键弹出「是否断开」，别的键弹出本机菜单
 * （看着就像「能连上但控制不了对方」）。
 *
 * 所以这里：ALPHABETIC 直接认键盘；其余按设备名兜底，名字里带遥控 / 手柄 / 红外之类字样的
 * 一律不算键盘，剩下的必须名字里真带 keyboard 才算。
 */
object KeyboardDevices {
    /** 名字里出现这些就不是键盘（电视遥控、红外接收、手柄、摄像头、厂商私有按键设备） */
    private val NOT_KEYBOARD = listOf(
        "ir receiver",
        "keypad",
        "remote",
        "gamepad",
        "joystick",
        "controller",
        "ucontrol",
        "camera",
        "owl",
        "consumer control",
        "system control",
        "avrcp",
    )

    /** 这个按键是不是外接键盘发出来的（遥控器、手柄、虚拟键盘、软键盘都不是） */
    fun isKeyboard(event: KeyEvent): Boolean = isKeyboardDevice(event.device)

    /**
     * 电视上现在插着几把能用键盘的设备（遥控、红外、手柄、摄像头不算）。
     *
     * 给「按键本身认不出是谁发的」那种情况兜底：MTK 这类电视盒子会把外接键盘的 Esc
     * 改写成「返回」再重新派发一遍，重发的事件 [KeyEvent.getDevice] 是空的（或者被标成虚拟设备），
     * 只看事件本身会把键盘当成遥控器——Esc 就落到本机返回键，弹出「是否断开」。
     * 这时按「机器上有没有外接键盘」来判断，才不会把键盘的 Esc 当遥控器的返回。
     */
    fun anyExternalKeyboard(): Boolean {
        for (id in InputDevice.getDeviceIds()) {
            val d = InputDevice.getDevice(id) ?: continue
            if (isKeyboardDevice(d)) return true
        }
        return false
    }

    private fun isKeyboardDevice(d: InputDevice?): Boolean {
        if (d == null) return false
        if (d.isVirtual) return false
        if (d.keyboardType == InputDevice.KEYBOARD_TYPE_ALPHABETIC) return true
        val name = d.name?.lowercase() ?: return false
        if (NOT_KEYBOARD.any { name.contains(it) }) return false
        return name.contains("keyboard")
    }
}
