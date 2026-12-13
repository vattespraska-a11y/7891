pub mod aoi;
pub mod combat;
pub mod persistence;
pub mod protocol;
pub mod server;
pub mod world;

#[cfg(test)]
mod tests {
    use std::net::TcpStream;
    use std::time::{Duration, Instant};

    use crate::aoi::SpatialAoi;
    use crate::combat::*;
    use crate::persistence::{PersistenceStore, PlayerSaveRecord};
    use crate::protocol::*;
    use crate::server::RunningServer;
    use crate::world::{WorldState, ZONE_CANGWU, ZONE_VILLAGE};

    #[test]
    fn prop_protocol_roundtrip_all_messages() {
        let client_cases = vec![
            ClientMsg::LoginReq { account: "shenyan01".into(), display_name: "沈砚".into(), appearance_id: 0 },
            ClientMsg::MoveInput { seq: 42, x: 12.5, y: 0.25, z: -8.75, yaw_deg: 185.5, state_flags: 2 },
            ClientMsg::AttackReq { combo_step: 3, dir_x: 0.6, dir_z: -0.8 },
            ClientMsg::SkillReq { skill_id: 4, dir_x: 1.0, dir_z: 0.0 },
            ClientMsg::ChatSend { channel: 0, text: "苍梧山世界Boss开团！".into() },
            ClientMsg::ZoneTransfer { zone_id: 1 },
            ClientMsg::PartyReq { action: 1, party_id: 7 },
            ClientMsg::Ping { client_time_ms: 1_700_000_000_123 },
        ];
        for m in client_cases {
            let wire = encode_client(&m);
            let len = u32::from_le_bytes([wire[0], wire[1], wire[2], wire[3]]) as usize;
            assert_eq!(len, wire.len() - 4);
            let dec = decode_client_body(&wire[4..]).unwrap();
            assert_eq!(dec, m);
        }

        let server_cases = vec![
            ServerMsg::LoginAck {
                ok: true, entity_id: 1001, zone_id: 0, server_tick: 12,
                hp: 120, max_hp: 120, qi: 45, max_qi: 45, level: 3,
                cultivation: 99, gold: 250, x: 1.0, y: 0.0, z: 6.0, msg: "欢迎".into(),
            },
            ServerMsg::WorldSnapshot {
                server_tick: 88, zone_id: 1, online_total: 16,
                entities: vec![SnapshotEntity {
                    entity_id: 1005, kind: 2, appearance_id: 2, x: 0.0, y: 0.0, z: 0.0,
                    yaw_deg: 90.0, hp: 2500, max_hp: 3000, qi: 0, max_qi: 0,
                    level: 10, state_flags: 6, party_id: 0, name: "苍梧剑魔·玄冥".into(),
                }],
            },
            ServerMsg::CombatEvent {
                attacker_id: 1001, target_id: 1005, skill_id: 14, amount: 185,
                is_crit: true, is_dodged: false, target_hp_after: 2315, target_max_hp: 3000,
            },
            ServerMsg::BossTelegraph {
                boss_id: 1005, shape: 0, x: 2.5, z: -3.5, radius: 5.2, yaw_deg: 45.0, cast_ms: 1100,
            },
            ServerMsg::ChatBroadcast {
                channel: 2, sender_id: 1001, sender_name: "沈砚".into(), text: "注意躲红圈".into(),
            },
            ServerMsg::SystemNotice { kind: 2, text: "Boss倒地".into() },
            ServerMsg::PlayerStats {
                entity_id: 1001, hp: 110, max_hp: 120, qi: 30, max_qi: 45,
                level: 2, cultivation: 15, gold: 300, party_id: 3, zone_id: 1,
            },
            ServerMsg::Pong { client_time_ms: 999, server_tick: 77 },
        ];
        for m in server_cases {
            let wire = encode_server(&m);
            let dec = decode_server_body(&wire[4..]).unwrap();
            assert_eq!(dec, m);
        }
    }

    #[test]
    fn prop_aoi_symmetry_and_bijection_500_moves() {
        let mut aoi = SpatialAoi::new();
        let mut pos: Vec<(u64, u8, f32, f32)> = Vec::new();
        let mut seed = 123456789u64;
        let mut next_f = || {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            (((seed >> 33) as f32) / (u32::MAX as f32)) * 200.0 - 100.0
        };
        for id in 1..=60u64 {
            let z = (id % 3) as u8;
            let x = next_f();
            let zz = next_f();
            aoi.upsert(id, z, x, zz);
            pos.push((id, z, x, zz));
        }
        assert!(aoi.check_invariants());
        for step in 0..500 {
            let idx = step % pos.len();
            let (id, mut z, _, _) = pos[idx];
            if step % 25 == 0 {
                z = (z + 1) % 3;
            }
            let x = next_f();
            let zz = next_f();
            pos[idx] = (id, z, x, zz);
            aoi.upsert(id, z, x, zz);
            assert!(aoi.check_invariants());
        }
        // Symmetry invariant: A sees B <=> B sees A
        for &(a_id, az, ax, azz) in &pos {
            let near_a = aoi.query_nearby(az, ax, azz);
            for &(b_id, bz, bx, bzz) in &pos {
                let a_sees_b = near_a.contains(&b_id);
                let b_sees_a = aoi.query_nearby(bz, bx, bzz).contains(&a_id);
                assert_eq!(a_sees_b, b_sees_a, "AOI asymmetry between {a_id} and {b_id}");
                if az != bz {
                    assert!(!a_sees_b, "cross-zone leak");
                }
            }
        }
    }

    #[test]
    fn prop_combat_iframes_cooldown_and_boss_coop_rewards() {
        let tmp_dir = std::env::temp_dir().join("shanhe_mmo_test_world");
        let _ = std::fs::remove_dir_all(&tmp_dir);
        let mut world = WorldState::new(PersistenceStore::new(&tmp_dir));
        let mut out = Vec::new();

        // Login 2 players and transfer both to Cangwu World Boss arena (0,0,0)
        world.handle_client_msg(1, ClientMsg::LoginReq { account: "p1".into(), display_name: "沈砚".into(), appearance_id: 0 }, &mut out);
        world.handle_client_msg(2, ClientMsg::LoginReq { account: "p2".into(), display_name: "林朝晚".into(), appearance_id: 1 }, &mut out);
        world.handle_client_msg(1, ClientMsg::ZoneTransfer { zone_id: ZONE_CANGWU }, &mut out);
        world.handle_client_msg(2, ClientMsg::ZoneTransfer { zone_id: ZONE_CANGWU }, &mut out);
        // Move both right next to Boss at (0,0,0)
        for p in world.players.values_mut() {
            p.x = 0.0;
            p.z = 2.0;
            p.level = 20; // strong enough to defeat boss in test loop
            p.max_hp = max_hp_for_level(20);
            p.hp = p.max_hp;
            p.max_qi = max_qi_for_level(20);
            p.qi = p.max_qi;
        }
        let pids: Vec<u64> = world.players.keys().copied().collect();
        for pid in &pids {
            world.aoi.upsert(*pid, ZONE_CANGWU, 0.0, 2.0);
        }

        // Verify i-frame dash avoids damage
        world.step_tick(&mut out);
        world.handle_client_msg(1, ClientMsg::SkillReq { skill_id: SKILL_DASH, dir_x: 0.0, dir_z: 1.0 }, &mut out);
        let p1_id = world.conn_to_entity[&1];
        assert!(world.players[&p1_id].iframe_until_ms > world.now_ms);

        // Co-op fight boss until killed
        let boss_id = world.mobs.values().find(|m| m.is_boss && m.zone_id == ZONE_CANGWU).unwrap().entity_id;
        let mut boss_killed = false;
        for t in 0..220 {
            world.step_tick(&mut out);
            if t % 7 == 0 {
                world.handle_client_msg(1, ClientMsg::AttackReq { combo_step: ((t % 3) + 1) as u8, dir_x: 0.0, dir_z: -1.0 }, &mut out);
                world.handle_client_msg(2, ClientMsg::AttackReq { combo_step: ((t % 3) + 1) as u8, dir_x: 0.0, dir_z: -1.0 }, &mut out);
            }
            if t % 40 == 0 {
                world.handle_client_msg(1, ClientMsg::SkillReq { skill_id: SKILL_ULT, dir_x: 0.0, dir_z: -1.0 }, &mut out);
                world.handle_client_msg(2, ClientMsg::SkillReq { skill_id: SKILL_CONE, dir_x: 0.0, dir_z: -1.0 }, &mut out);
            }
            if world.mobs[&boss_id].hp == 0 {
                boss_killed = true;
                break;
            }
        }
        assert!(boss_killed, "2 co-op players should defeat World Boss");
        for pid in &pids {
            assert_eq!(world.players[pid].boss_kills, 1, "both contributors must receive boss_kills credit");
            assert!(world.players[pid].gold >= 330, "both contributors must receive boss gold");
        }
        let _ = std::fs::remove_dir_all(&tmp_dir);
    }

    #[test]
    fn prop_persistence_atomic_recovery() {
        let tmp_dir = std::env::temp_dir().join("shanhe_mmo_test_persist");
        let _ = std::fs::remove_dir_all(&tmp_dir);
        let store = PersistenceStore::new(&tmp_dir);

        let mut rec = PlayerSaveRecord::default_new("Hero_01", "沈砚", 0);
        rec.level = 5;
        rec.gold = 888;
        store.save_atomic(&rec).unwrap();
        rec.gold = 999;
        store.save_atomic(&rec).unwrap(); // creates valid .bak (gold=888) and live (gold=999)

        // Corrupt live save -> must recover from .bak cleanly
        std::fs::write(tmp_dir.join("hero_01.sav"), "CORRUPT_GARBAGE").unwrap();
        let (loaded, recovered) = store.load_or_recover("Hero_01");
        assert!(recovered);
        assert_eq!(loaded.unwrap().gold, 888);

        let _ = std::fs::remove_dir_all(&tmp_dir);
    }

    #[test]
    fn live_tcp_32_concurrent_clients_stress_test() {
        let tmp_dir = std::env::temp_dir().join("shanhe_mmo_test_tcp32");
        let _ = std::fs::remove_dir_all(&tmp_dir);
        let srv = RunningServer::start("127.0.0.1:0", tmp_dir.clone()).unwrap();
        let addr = srv.local_addr;

        let t0 = Instant::now();
        let mut handles = Vec::new();
        for idx in 0..32u32 {
            handles.push(std::thread::spawn(move || {
                let mut stream = TcpStream::connect(addr).unwrap();
                stream.set_read_timeout(Some(Duration::from_secs(4))).unwrap();
                stream.set_nodelay(true).unwrap();

                let login = encode_client(&ClientMsg::LoginReq {
                    account: format!("stress_{idx}"),
                    display_name: format!("侠客{idx}"),
                    appearance_id: (idx % 3) as u8,
                });
                write_frame(&mut stream, &login).unwrap();

                let mut got_ack = false;
                let mut got_snap = false;
                let mut max_seen = 0usize;

                // Send movement + attack + ping
                for step in 1..=6u32 {
                    let mv = encode_client(&ClientMsg::MoveInput {
                        seq: step,
                        x: (idx as f32) * 0.4,
                        y: 0.0,
                        z: 4.0 + (step as f32) * 0.2,
                        yaw_deg: 45.0,
                        state_flags: 1,
                    });
                    write_frame(&mut stream, &mv).unwrap();
                    if step == 3 {
                        let ping = encode_client(&ClientMsg::Ping { client_time_ms: 1234 });
                        write_frame(&mut stream, &ping).unwrap();
                    }
                    std::thread::sleep(Duration::from_millis(35));
                }

                let deadline = Instant::now() + Duration::from_secs(3);
                let mut got_pong = false;
                while Instant::now() < deadline && !(got_ack && got_snap && got_pong) {
                    if let Ok(body) = read_frame(&mut stream) {
                        if let Ok(msg) = decode_server_body(&body) {
                            match msg {
                                ServerMsg::LoginAck { ok, zone_id, .. } => {
                                    assert!(ok && zone_id == ZONE_VILLAGE);
                                    got_ack = true;
                                }
                                ServerMsg::WorldSnapshot { entities, .. } => {
                                    max_seen = max_seen.max(entities.len());
                                    if entities.len() >= 10 {
                                        got_snap = true;
                                    }
                                }
                                ServerMsg::Pong { client_time_ms, .. } => {
                                    assert_eq!(client_time_ms, 1234);
                                    got_pong = true;
                                }
                                _ => {}
                            }
                        }
                    }
                }
                assert!(got_ack, "client {idx} missing LoginAck");
                assert!(got_snap, "client {idx} missing multi-player AOI snapshot (max_seen={max_seen})");
                assert!(got_pong, "client {idx} missing Pong");
            }));
        }

        for h in handles {
            h.join().unwrap();
        }
        let elapsed_ms = t0.elapsed().as_millis();
        eprintln!("STRESS_32_CLIENTS PASS in {elapsed_ms} ms");
        srv.shutdown();
        let _ = std::fs::remove_dir_all(&tmp_dir);
    }
}
