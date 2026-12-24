// SPDX-License-Identifier: GPL-3.0-or-later
// The window only. Everything RetroPC does is in retropc-core (Swift), which the page starts as a
// sidecar and talks to over stdin and stdout: see ../src/core.ts.

pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_shell::init())
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .run(tauri::generate_context!())
        .expect("RetroPC couldn't start");
}
