// PlaneChat photo/video handoff.
//
// Photos and videos are far too big for BLE chat, so PlaneChat hands
// them to the operating system instead:
//   Apple (iPhone/iPad/Mac): the "PlaneChat AirDrop" Shortcut
//     (shortcuts://run-shortcut) and/or the share sheet, where
//     AirDrop is the first option. See docs/AIRDROP.md to create
//     the Shortcut — it takes two minutes, once.
//   Android/Windows: the system share sheet / Nearby Share.
//     That is NOT AirDrop and is labelled as such.
//
// Honest limits, by design:
// - A shortcuts:// URL cannot carry the file itself. It can only
//   start the Shortcut (with text input). So the reliable path for
//   the actual file is the share sheet (Web Share API with files),
//   where AirDrop appears on Apple devices. The Shortcut button is
//   there for people whose Shortcut picks the file itself (e.g.
//   "Select Photos" -> AirDrop), exactly as Caspar asked.
// - PlaneChat cannot confirm the other person accepted/received
//   anything. The in-chat placeholder says "handed off", never
//   "delivered".

export const AIRDROP_SHORTCUT_NAME = "PlaneChat AirDrop";

// shortcuts://run-shortcut?name=PlaneChat%20AirDrop&input=text&text=…
// `input` is descriptive text only (file name/kind); the file bytes
// cannot travel through a URL. Returns null for an empty name.
export function buildShortcutUrl(inputText = "", name = AIRDROP_SHORTCUT_NAME) {
  const cleanName = String(name || "").trim();
  if (!cleanName) return null;
  const params = new URLSearchParams({ name: cleanName });
  const text = String(inputText || "").trim().slice(0, 500);
  if (text) {
    params.set("input", "text");
    params.set("text", text);
  }
  return `shortcuts://run-shortcut?${params.toString()}`;
}

export function detectPlatform(userAgent = "", maxTouchPoints = 0) {
  const ua = String(userAgent || "");
  if (/iPhone|iPad|iPod/i.test(ua)) return "ios";
  // iPadOS Safari/Bluefy may report as Macintosh with touch.
  if (/Macintosh|Mac OS X/i.test(ua)) {
    return maxTouchPoints > 1 ? "ios" : "mac";
  }
  if (/Android/i.test(ua)) return "android";
  if (/Windows/i.test(ua)) return "windows";
  return "other";
}

export const isApplePlatform = (platform) =>
  platform === "ios" || platform === "mac";

// "photo" | "video" | null from a File-like {type, name}.
export function mediaKind(file) {
  if (!file) return null;
  const type = String(file.type || "").toLowerCase();
  if (type.startsWith("image/")) return "photo";
  if (type.startsWith("video/")) return "video";
  const name = String(file.name || "").toLowerCase();
  if (/\.(jpe?g|png|gif|webp|heic|heif|avif|bmp|tiff?)$/.test(name)) {
    return "photo";
  }
  if (/\.(mp4|mov|m4v|webm|mkv|avi|3gp)$/.test(name)) return "video";
  return null;
}

export function formatBytes(size) {
  const n = Number(size);
  if (!Number.isFinite(n) || n < 0) return "";
  if (n < 1024) return `${Math.round(n)} B`;
  if (n < 1024 ** 2) return `${(n / 1024).toFixed(1)} KB`;
  if (n < 1024 ** 3) return `${(n / 1024 ** 2).toFixed(1)} MB`;
  return `${(n / 1024 ** 3).toFixed(2)} GB`;
}

// What the handoff panel should offer, in order. `canShareFiles`
// is the result of navigator.canShare({files:[file]}) where known.
export function handoffPlan({ platform, canShareFiles = false } = {}) {
  if (isApplePlatform(platform)) {
    return {
      primary: "shortcut",
      actions: [
        { id: "shortcut", label: "AirDrop via Shortcut",
          note: "Runs your “PlaneChat AirDrop” Shortcut. " +
            "A Shortcut URL can't carry the file, so your Shortcut " +
            "picks it (setup in docs/AIRDROP.md)." },
        { id: "share", label: "Share sheet (AirDrop)",
          note: canShareFiles
            ? "Sends this exact file to the share sheet — tap AirDrop, then their device."
            : "This browser can't share files directly; use the Shortcut, or share from Photos/Files.",
          disabled: !canShareFiles },
      ],
    };
  }
  if (platform === "android") {
    return {
      primary: "share",
      actions: [
        { id: "share", label: "Nearby Share / share sheet",
          note: canShareFiles
            ? "Android nearby sharing — not AirDrop. The other device needs Nearby Share (or another app in the sheet)."
            : "This browser can't share files directly; share the file from your gallery/files app instead.",
          disabled: !canShareFiles },
      ],
    };
  }
  if (platform === "windows") {
    return {
      primary: "share",
      actions: [
        { id: "share", label: "Windows share / Nearby sharing",
          note: canShareFiles
            ? "Windows nearby sharing — not AirDrop. It only reaches Windows devices with nearby sharing on."
            : "This browser can't share files directly; right-click the file in Explorer → Share instead (Windows sharing, not AirDrop).",
          disabled: !canShareFiles },
      ],
    };
  }
  return {
    primary: "share",
    actions: [
      { id: "share", label: "Share sheet",
        note: canShareFiles
          ? "Hand the file to the system share sheet."
          : "This browser can't share files directly; share it from your files app instead.",
        disabled: !canShareFiles },
    ],
  };
}

// In-chat placeholder. Says handed off, never delivered: PlaneChat
// has no way to know whether AirDrop/share was accepted.
export function placeholderText(file, via) {
  const kind = mediaKind(file) || "file";
  const name = String(file?.name || "").slice(0, 120);
  const size = formatBytes(file?.size);
  const label = kind === "photo" ? "Photo" : kind === "video" ? "Video" : "File";
  const route = {
    shortcut: "AirDrop Shortcut",
    share: "share sheet",
  }[via] || "handoff";
  return `${label} handed off via ${route}` +
    `${name ? `: ${name}` : ""}${size ? ` (${size})` : ""}` +
    " — PlaneChat can't confirm receipt; check they got it.";
}

export function shortcutInputText(file) {
  const kind = mediaKind(file) || "file";
  const name = String(file?.name || "").slice(0, 120);
  return `PlaneChat ${kind}${name ? `: ${name}` : ""}`;
}
