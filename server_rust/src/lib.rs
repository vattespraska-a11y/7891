pub mod aoi;
pub mod combat;
pub mod persistence;
pub mod protocol;
pub mod server;
pub mod world;

#[cfg(test)]
mod tests {
    use std::net::TcpStream;
    use std::sync::Arc;
    use std::time::{Duration, Instant};

    use crate::aoi::SpatialAoi;
    use crate::combat::*;
    use crate::persistence::{PersistenceStore, PlayerSaveRecord};
    use crate::protocol::*;
    use crate::server::RunningServer;
    use crate::world::{WorldState, MOVE_BURST_SLACK_M, WORLD_BOUND_XZ, ZONE_CANGWU, ZONE_VILLAGE};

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
                entities: Arc::new(vec![SnapshotEntity {
                    entity_id: 1005, kind: 2, appearance_id: 2, x: 0.0, y: 0.0, z: 0.0,
                    yaw_deg: 90.0, hp: 2500, max_hp: 3000, qi: 0, max_qi: 0,
                    level: 10, state_flags: 6, party_id: 0, name: Arc::from("苍梧剑魔·玄冥"),
                }]),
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

    /// BUG-01 & BUG-03 回归属性测试：任意极端/NaN/Inf/越界坐标输入均不得突破世界边界或污染 AOI
    #[test]
    fn prop_bug01_bug03_world_bounds_and_finite_closure() {
        let tmp_dir = std::env::temp_dir().join("shanhe_mmo_prop_bounds");
        let _ = std::fs::remove_dir_all(&tmp_dir);
        let mut world = WorldState::new(PersistenceStore::new(&tmp_dir));
        let mut out = Vec::new();
        world.handle_client_msg(1, ClientMsg::LoginReq { account: "b1".into(), display_name: "越界测试".into(), appearance_id: 0 }, &mut out);
        let pid = world.conn_to_entity[&1];
        // 将玩家置于边界边缘 139.5，然后连续注入超远距离与非有限浮点
        world.players.get_mut(&pid).unwrap().x = 139.5;
        world.players.get_mut(&pid).unwrap().z = -139.5;

        let adversarial: [(f32, f32, f32, f32); 9] = [
            (10_000.0, 0.0, -10_000.0, 45.0),
            (f32::MAX, 500.0, f32::MIN, -720.0),
            (f32::NAN, 0.0, 0.0, 0.0),
            (0.0, f32::INFINITY, 0.0, 0.0),
            (0.0, 0.0, f32::NEG_INFINITY, 0.0),
            (10.0, 0.0, 10.0, f32::NAN),
            (1e38, -999.0, -1e38, 1e10),
            (-141.0, 99.0, 141.0, 360.0),
            (140.5, -20.0, -140.5, 0.0),
        ];
        for (idx, &(nx, ny, nz, yaw)) in adversarial.iter().enumerate() {
            world.step_tick(&mut out);
            world.handle_client_msg(1, ClientMsg::MoveInput { seq: idx as u32 + 1, x: nx, y: ny, z: nz, yaw_deg: yaw, state_flags: 1 }, &mut out);
            let p = &world.players[&pid];
            assert!(p.x.is_finite() && p.y.is_finite() && p.z.is_finite() && p.yaw_deg.is_finite());
            assert!(p.x.abs() <= WORLD_BOUND_XZ, "x escaped world bounds: {}", p.x);
            assert!(p.z.abs() <= WORLD_BOUND_XZ, "z escaped world bounds: {}", p.z);
            assert!((-10.0..=60.0).contains(&p.y), "y escaped world bounds: {}", p.y);
            assert!((0.0..360.0).contains(&p.yaw_deg), "yaw out of [0,360): {}", p.yaw_deg);
            assert!(world.aoi.check_invariants());
        }
        let _ = std::fs::remove_dir_all(&tmp_dir);
    }

    /// BUG-02 回归属性测试：同 Tick 洪泛 200 个 MoveInput 包不得绕过防加速瞬移
    #[test]
    fn prop_bug02_anti_speedhack_zero_dt_packet_spam() {
        let tmp_dir = std::env::temp_dir().join("shanhe_mmo_prop_spam");
        let _ = std::fs::remove_dir_all(&tmp_dir);
        let mut world = WorldState::new(PersistenceStore::new(&tmp_dir));
        let mut out = Vec::new();
        world.handle_client_msg(1, ClientMsg::LoginReq { account: "spam".into(), display_name: "瞬移测试".into(), appearance_id: 0 }, &mut out);
        let pid = world.conn_to_entity[&1];
        let (x0, z0) = (world.players[&pid].x, world.players[&pid].z);

        // 同一 tick (dt_ms == 0) 连续发送 200 次全速向前请求
        for seq in 1..=200u32 {
            world.handle_client_msg(
                1,
                ClientMsg::MoveInput { seq, x: x0 + (seq as f32) * 5.0, y: 0.0, z: z0, yaw_deg: 0.0, state_flags: 1 },
                &mut out,
            );
        }
        let p = &world.players[&pid];
        let net_dist = ((p.x - x0).powi(2) + (p.z - z0).powi(2)).sqrt();
        assert!(
            net_dist <= MOVE_BURST_SLACK_M + 1e-3,
            "same-tick packet spam bypassed speed limit: moved {net_dist:.3}m > {:.3}m",
            MOVE_BURST_SLACK_M
        );
        let _ = std::fs::remove_dir_all(&tmp_dir);
    }

    /// BUG-04 回归属性测试：服务器启动第 0 Tick 首次近战攻击不得被错误吞掉
    #[test]
    fn prop_bug04_first_melee_not_dropped_on_tick_zero() {
        let tmp_dir = std::env::temp_dir().join("shanhe_mmo_prop_melee0");
        let _ = std::fs::remove_dir_all(&tmp_dir);
        let mut world = WorldState::new(PersistenceStore::new(&tmp_dir));
        let mut out = Vec::new();
        world.handle_client_msg(1, ClientMsg::LoginReq { account: "m0".into(), display_name: "首刀".into(), appearance_id: 0 }, &mut out);
        let pid = world.conn_to_entity[&1];
        let mob_id = world.mobs.values().find(|m| m.zone_id == ZONE_VILLAGE).unwrap().entity_id;
        let (mx, mz) = (world.mobs[&mob_id].x, world.mobs[&mob_id].z);
        let hp_before = world.mobs[&mob_id].hp;
        {
            let p = world.players.get_mut(&pid).unwrap();
            p.x = mx;
            p.z = mz + 1.5;
        }
        world.aoi.upsert(pid, ZONE_VILLAGE, mx, mz + 1.5);
        assert_eq!(world.now_ms, 0);
        world.handle_client_msg(1, ClientMsg::AttackReq { combo_step: 1, dir_x: 0.0, dir_z: -1.0 }, &mut out);
        assert!(world.mobs[&mob_id].hp < hp_before, "first melee at tick 0 was silently dropped!");
        let _ = std::fs::remove_dir_all(&tmp_dir);
    }

    /// BUG-05 回归属性测试：compute_damage 对全部极端 i32 / NaN / Inf 输入全域无 panic 且 >= 1
    #[test]
    fn prop_bug05_combat_damage_total_and_overflow_free() {
        let atks = [i32::MIN, -1000, 0, 1, 50, i32::MAX];
        let defs = [i32::MIN, -1000, -1, 0, 50, i32::MAX];
        let mults = [f64::NAN, f64::INFINITY, f64::NEG_INFINITY, -5.0, 0.0, 0.1, 1.0, 2.8, 1e20];
        for &a in &atks {
            for &d in &defs {
                for &m in &mults {
                    for crit in [false, true] {
                        let dmg = compute_damage(a, d, m, crit);
                        assert!(dmg >= 1, "damage must be >= 1, got {dmg} for ({a},{d},{m},{crit})");
                    }
                }
            }
        }
    }

    /// BUG-06 回归属性测试：已损坏的主存档绝不能覆盖健康 .bak 备份（S-INV-2）
    #[test]
    fn prop_bug06_corrupt_live_never_overwrites_healthy_backup() {
        let tmp_dir = std::env::temp_dir().join("shanhe_mmo_prop_bak_guard");
        let _ = std::fs::remove_dir_all(&tmp_dir);
        let store = PersistenceStore::new(&tmp_dir);

        let mut rec = PlayerSaveRecord::default_new("guard_01", "沈砚", 0);
        rec.gold = 777;
        store.save_atomic(&rec).unwrap();
        rec.gold = 888;
        store.save_atomic(&rec).unwrap(); // .bak=777, live=888

        // 破坏主档后再次保存，验证 .bak 仍保留健康的 777 而非被损坏数据覆盖
        let live_path = tmp_dir.join("guard_01.sav");
        std::fs::write(&live_path, "TRUNCATED_CORRUPT").unwrap();
        rec.gold = 999;
        store.save_atomic(&rec).unwrap();

        // 再次破坏主档，必须能从 .bak 恢复 777
        std::fs::write(&live_path, "CORRUPT_AGAIN").unwrap();
        let (loaded, recovered) = store.load_or_recover("guard_01");
        assert!(recovered, "healthy .bak was overwritten by corrupt live file!");
        assert_eq!(loaded.unwrap().gold, 777);
        let _ = std::fs::remove_dir_all(&tmp_dir);
    }

    /// BUG-07 回归属性测试：修为/金币/击杀计数饱和加法不溢出，死亡怪物移出 AOI
    #[test]
    fn prop_bug07_saturation_and_dead_mob_eviction() {
        let tmp_dir = std::env::temp_dir().join("shanhe_mmo_prop_sat");
        let _ = std::fs::remove_dir_all(&tmp_dir);
        let mut world = WorldState::new(PersistenceStore::new(&tmp_dir));
        let mut out = Vec::new();
        world.handle_client_msg(1, ClientMsg::LoginReq { account: "sat".into(), display_name: "饱和".into(), appearance_id: 0 }, &mut out);
        let pid = world.conn_to_entity[&1];
        let mob_id = world.mobs.values().find(|m| m.zone_id == ZONE_VILLAGE).unwrap().entity_id;
        let (mx, mz) = (world.mobs[&mob_id].x, world.mobs[&mob_id].z);
        {
            let p = world.players.get_mut(&pid).unwrap();
            p.x = mx;
            p.z = mz + 1.0;
            p.level = 99;
            p.gold = u32::MAX - 5;
            p.cultivation = u32::MAX - 5;
        }
        world.mobs.get_mut(&mob_id).unwrap().hp = 1;
        world.aoi.upsert(pid, ZONE_VILLAGE, mx, mz + 1.0);

        world.handle_client_msg(1, ClientMsg::AttackReq { combo_step: 1, dir_x: 0.0, dir_z: -1.0 }, &mut out);
        assert_eq!(world.mobs[&mob_id].hp, 0);
        assert_eq!(world.players[&pid].gold, u32::MAX);
        assert_eq!(world.players[&pid].cultivation, u32::MAX);
        assert!(world.aoi.cell_of(mob_id).is_none(), "dead mob must be evicted from AOI");
        assert!(world.aoi.check_invariants());
        let _ = std::fs::remove_dir_all(&tmp_dir);
    }
}
