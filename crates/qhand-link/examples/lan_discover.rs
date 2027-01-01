//! 临时探针 v3：跑一份跟客户端同源的发现层，打印现在局域网里看见的设备。

use std::time::Duration;

fn main() {
    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .unwrap();
    rt.block_on(async {
        let public = *qhand_link::secure::Identity::generate().public();
        let (_tx, mode) = tokio::sync::watch::channel(qhand_proto::discovery::LanDiscovery::Full);
        let discover = qhand_link::discover::Discover::start(qhand_link::discover::Options {
            public,
            name: "probe".into(),
            os: "macos".into(),
            port: 0,
            mode,
            iface: None,
        });
        for i in 1..=4 {
            tokio::time::sleep(Duration::from_secs(3)).await;
            let peers = discover.peers();
            println!("--- 第 {i} 次（6/9/12/15 秒）: {} 台 ---", peers.len());
            for p in &peers {
                let addr = discover.addr(&p.fp8);
                println!(
                    "  fp8={} name={} os={} port={} caps={:?} busy={} addr={:?}",
                    qhand_link::discover::hex(&p.fp8),
                    p.name,
                    p.os,
                    p.port,
                    p.caps,
                    p.caps & qhand_proto::discovery::FEATURE_BUSY != 0,
                    addr.map(|a| a.to_string())
                );
            }
        }
    });
}
