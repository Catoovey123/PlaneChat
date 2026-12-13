// MediaHandoff.cs — photo/video handoff on Windows. PlaneChat chat
// itself is text over Bluetooth (native device-to-device BLE,
// peripheral + central — no ESP32/Pi or other hardware required);
// media never travels over BLE. Windows has no AirDrop: the chosen
// file is handed to Windows Share / nearby sharing via Explorer
// (see MainForm.AttachMedia — DataTransferManager needs HWND COM
// interop from WinForms, unverified here, so we open Explorer with
// the file selected and say so honestly instead of faking a share
// sheet). The in-chat placeholder is a local note only: it is not
// sent to the peer and never claims receipt.
using System;
using System.IO;

namespace PlaneChat
{
    public static class MediaHandoff
    {
        public const string ShareLabel =
            "Windows Share / nearby sharing (not AirDrop)";
        public const string HandoffKind = "windows-share-explorer";

        public const string FileDialogFilter =
            "Photos and videos|*.jpg;*.jpeg;*.png;*.gif;*.heic;*.webp;" +
            "*.bmp;*.mov;*.mp4;*.m4v;*.avi;*.mkv;*.webm|All files|*.*";

        private static readonly string[] PhotoExtensions =
            { ".jpg", ".jpeg", ".png", ".gif", ".heic", ".webp", ".bmp" };
        private static readonly string[] VideoExtensions =
            { ".mov", ".mp4", ".m4v", ".avi", ".mkv", ".webm" };

        public static bool IsPhotoOrVideo(string path) =>
            IsVideo(path) || HasExtension(path, PhotoExtensions);

        public static bool IsVideo(string path) =>
            HasExtension(path, VideoExtensions);

        private static bool HasExtension(string path, string[] extensions)
        {
            if (string.IsNullOrEmpty(path)) return false;
            string ext = Path.GetExtension(path);
            foreach (string candidate in extensions)
                if (string.Equals(ext, candidate,
                        StringComparison.OrdinalIgnoreCase))
                    return true;
            return false;
        }

        public static string KindLabel(string path) =>
            IsVideo(path) ? "Video" : "Photo";

        // Never claims delivery: handed to Explorer/Windows Share is
        // all we know.
        public static string PlaceholderText(string path)
        {
            string name = string.IsNullOrEmpty(path)
                ? "" : " (" + Path.GetFileName(path) + ")";
            return KindLabel(path) +
                " handed off to Windows Share / nearby sharing via " +
                "Explorer (not AirDrop)" + name +
                " — PlaneChat can't confirm receipt";
        }

        // explorer.exe argument that opens the folder with the file
        // selected, ready for right-click > Share.
        public static string ExplorerSelectArguments(string path) =>
            "/select,\"" + path + "\"";
    }
}
