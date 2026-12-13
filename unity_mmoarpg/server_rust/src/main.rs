use std::env;
use std::path::PathBuf;
use std::thread;
use std::time::Duration;

use shanhe_mmo_server::server::RunningServer;

fn main() {
    let mut bind = "0.0.0.0:7891".to_string();
    let mut save_dir = PathBuf::from("save_data/players");
    let args: Vec<String> = env::args().collect();
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--bind" if i + 1 < args.len() => {
                bind = args[i + 1].clone();
                i += 2;
            }
            "--save-dir" if i + 1 < args.len() => {
                save_dir = PathBuf::from(&args[i + 1]);
                i += 2;
            }
            _ => i += 1,
        }
    }

    match RunningServer::start(&bind, save_dir.clone()) {
        Ok(srv) => {
            println!("====================================================");
            println!("  《山河剑行 MMOARPG》Rust 权威服务器 v0.6.0 已启动");
            println!("  监听地址 : {}", srv.local_addr);
            println!("  Tick 频率: 20 Hz | AOI 九宫格: 24m | 区域: 三界");
            println!("  存档目录 : {}", save_dir.display());
            println!("  按 Ctrl+C 安全存盘退出");
            println!("====================================================");
            loop {
                thread::sleep(Duration::from_secs(60));
            }
        }
        Err(e) => {
            eprintln!("[ERROR] 启动失败: {e}");
            std::process::exit(1);
        }
    }
}
