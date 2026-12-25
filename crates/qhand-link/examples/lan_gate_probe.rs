//! 临时探针 v5：本机起一个局域网被控端（用库里真实的配对规则 `host::pairing`），
//! 把每个连进来的控制端到底被怎么对待原样打出来——放行（配对了 / 刚配对）、拒绝（要配对 / 配对码不对）。
//! 用法：lan_gate_probe <port> [pairing-code] [known-controller-pubkey-hex,...]
//! 配合 lan_handshake / lan_session 用。

use std::sync::Arc;

use qhand_link::host::pairing::{Pairing, PairingState, PairingStore};
use qhand_link::host::{Gate, HostStreams, Incoming};
use qhand_link::lan::{LanHost, Options};
use qhand_link::secure::{Identity, PairingAttempt};
use qhand_proto::handshake::PublicKey;

struct Print;

impl PairingStore for Print {
    fn changed(&self, state: &PairingState) {
        println!(
            "[gate] 配对码 = {}，暂停 = {}，配对过 {} 个",
            state.code,
            state.locked,
            state.paired.len()
        );
    }
}

struct ProbeGate {
    identity: Identity,
    pairing: Pairing,
}

impl Gate for ProbeGate {
    fn identity(&self) -> Identity {
        self.identity.clone()
    }

    fn begin_pairing(&self) -> Option<Box<dyn PairingAttempt + '_>> {
        self.pairing.begin()
    }

    fn is_known(&self, key: &PublicKey) -> bool {
        self.pairing.is_known(key)
    }
}

fn main() {
    let mut args = std::env::args().skip(1);
    let port: u16 = args.next().expect("port").parse().unwrap();
    let code = args.next().filter(|c| !c.is_empty());
    let known: Vec<String> = args
        .next()
        .map(|k| k.split(',').map(|x| x.trim().to_string()).collect())
        .unwrap_or_default();

    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .unwrap();
    rt.block_on(async move {
        let identity = Identity::generate();
        println!("[gate] 被控端身份 = {}", qhand_link::secure::hex(identity.public()));
        let saved = PairingState {
            code: code.clone().unwrap_or_default(),
            locked: false,
            paired: known
                .iter()
                .map(|k| qhand_link::host::pairing::Paired {
                    key: k.clone(),
                    name: "probe".into(),
                    since: 0,
                })
                .collect(),
        };
        let pairing = Pairing::new(Some(saved), Print);
        pairing.state();
        let gate = Arc::new(ProbeGate { identity, pairing });

        let g = Arc::clone(&gate);
        let session: qhand_link::lan::Session = Arc::new(move |inc: Incoming| {
            let gate = Arc::clone(&g);
            Box::pin(async move {
                let peer = inc.peer.ip;
                match HostStreams::open(&inc, 8, 8, &*gate).await {
                    Ok((_streams, admitted)) => {
                        println!(
                            "[host] {peer} 被放行（{:?}，TA 说自己是 {:?}，安全码 {}），会话 {:#x} 开着",
                            admitted.admission, admitted.name, admitted.safety, inc.session_id
                        );
                        // 会话要一直活着：连接丢掉就断了，这里挂着等控制端自己走
                        inc.conn.closed().await;
                        println!("[host] {peer} 的连接结束了");
                    }
                    Err(e) => {
                        println!("[host] {peer} 被拒绝：{e:#}");
                        inc.conn.closed().await;
                        println!("[host] {peer} 的连接关闭了：{:?}", inc.conn.close_reason());
                    }
                }
            })
        });
        let host = LanHost::start(Options { session, port }).expect("can't listen");
        println!("[host] 在 {}:{} 上听着", "0.0.0.0", host.port());
        tokio::time::sleep(std::time::Duration::from_secs(3600)).await;
    });
}
