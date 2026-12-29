#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]
#![cfg_attr(not(windows), allow(dead_code))]
#[cfg(windows)]
mod desktop;
mod engine;
mod model;
mod poll;
mod providers;
#[cfg(test)]
mod tests;
#[cfg(windows)]
fn main() {
    desktop::run()
}
#[cfg(not(windows))]
fn main() {
    eprintln!("Quota Pulse desktop requires Windows. Use cargo test for the portable engine.")
}
