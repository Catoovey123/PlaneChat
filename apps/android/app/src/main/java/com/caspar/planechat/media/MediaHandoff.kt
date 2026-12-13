package com.caspar.planechat.media

// Photo/video handoff on Android. PlaneChat chat itself is text over
// Bluetooth (native phone-to-phone BLE, peripheral + central — no
// ESP32/Pi or any other hardware required); media never travels over
// BLE. The chosen file is handed to the Android share sheet, where
// Nearby Share (Quick Share) may appear depending on the device.
// That is NOT AirDrop, and the copy says so everywhere. The in-chat
// placeholder is a local note only: it is not sent to the peer, and
// the share sheet gives PlaneChat no receipt confirmation.
// Pure logic (no Android types) so it is unit-testable on the JVM.
object MediaHandoff {
    const val CHOOSER_TITLE = "Nearby Share / share sheet (not AirDrop)"
    const val HANDOFF_KIND = "nearby-share"

    fun isPhotoOrVideo(mimeType: String?): Boolean =
        mimeType != null &&
            (mimeType.startsWith("image/") || mimeType.startsWith("video/"))

    fun kindLabel(mimeType: String?, fileName: String?): String = when {
        mimeType != null && mimeType.startsWith("video/") -> "Video"
        mimeType != null && mimeType.startsWith("image/") -> "Photo"
        fileName != null && fileName.substringAfterLast('.', "")
            .lowercase() in setOf("mov", "mp4", "m4v", "avi", "mkv", "webm") ->
            "Video"
        else -> "Photo"
    }

    // Never claims delivery: handed to the share sheet is all we know.
    fun placeholderText(fileName: String?, mimeType: String?): String {
        val name = if (fileName.isNullOrEmpty()) "" else " ($fileName)"
        return "${kindLabel(mimeType, fileName)} handed off to " +
            "Nearby Share / share sheet (not AirDrop)$name — " +
            "PlaneChat can't confirm receipt"
    }
}
