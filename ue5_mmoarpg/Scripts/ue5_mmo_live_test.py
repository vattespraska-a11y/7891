# -*- coding: utf-8 -*-
"""
《山河剑行》 UE 5.9 Python MMO 实时网络桥接与联调脚本 (ue5_mmo_live_test.py)

严格对齐 Rust 20Hz 权威 MMO 服务器 (`unity_mmoarpg/server_rust/src/protocol.rs`):
  - TCP 地址默认 127.0.0.1:7891
  - Little-Endian 二进制分帧: [u32 body_len_le][u16 opcode_le][payload...]
  - 完整实现客户端 0x0001..0x0008 与服务端 0x0101..0x0108 协议编解码。
  - 可在 UE 5.9 Python 编辑器/PIE 环境中直接调用，也可使用独立 Python 3 联调测试。
"""

import socket
import struct
import time
import argparse
from typing import Any, Dict, List, Optional, Tuple

try:
    import unreal  # type: ignore
    HAS_UNREAL = True
except ImportError:
    unreal = None
    HAS_UNREAL = False

# Client -> Server opcodes
OP_LOGIN_REQ = 0x0001
OP_MOVE_INPUT = 0x0002
OP_ATTACK_REQ = 0x0003
OP_SKILL_REQ = 0x0004
OP_CHAT_SEND = 0x0005
OP_ZONE_TRANSFER = 0x0006
OP_PARTY_REQ = 0x0007
OP_PING = 0x0008

# Server -> Client opcodes
OP_LOGIN_ACK = 0x0101
OP_WORLD_SNAPSHOT = 0x0102
OP_COMBAT_EVENT = 0x0103
OP_BOSS_TELEGRAPH = 0x0104
OP_CHAT_BROADCAST = 0x0105
OP_SYSTEM_NOTICE = 0x0106
OP_PLAYER_STATS = 0x0107
OP_PONG = 0x0108

MAX_FRAME_BYTES = 65_536
MAX_STR_BYTES = 256


def _pack_str(text: str) -> bytes:
    raw = text.encode("utf-8")[:MAX_STR_BYTES]
    # Ensure valid UTF-8 boundary if truncated
    while True:
        try:
            raw.decode("utf-8")
            break
        except UnicodeDecodeError:
            raw = raw[:-1]
    return struct.pack("<H", len(raw)) + raw


def _build_frame(opcode: int, payload: bytes) -> bytes:
    body = struct.pack("<H", opcode) + payload
    return struct.pack("<I", len(body)) + body


class BinReader:
    def __init__(self, data: bytes) -> None:
        self.data = data
        self.pos = 0

    def _take(self, n: int) -> bytes:
        if self.pos + n > len(self.data):
            raise ValueError("Unexpected EOF decoding Shanhe MMO frame")
        chunk = self.data[self.pos : self.pos + n]
        self.pos += n
        return chunk

    def u8(self) -> int:
        return self._take(1)[0]

    def u16(self) -> int:
        return struct.unpack("<H", self._take(2))[0]

    def u32(self) -> int:
        return struct.unpack("<I", self._take(4))[0]

    def i32(self) -> int:
        return struct.unpack("<i", self._take(4))[0]

    def u64(self) -> int:
        return struct.unpack("<Q", self._take(8))[0]

    def f32(self) -> float:
        return struct.unpack("<f", self._take(4))[0]

    def string(self) -> str:
        length = self.u16()
        if length > MAX_STR_BYTES:
            raise ValueError(f"String exceeds MAX_STR_BYTES: {length}")
        return self._take(length).decode("utf-8")


# --- Client Encoders (0x0001..0x0008) ---
def encode_login_req(account: str, display_name: str, appearance_id: int = 0) -> bytes:
    payload = _pack_str(account) + _pack_str(display_name) + struct.pack("<B", appearance_id & 0xFF)
    return _build_frame(OP_LOGIN_REQ, payload)


def encode_move_input(seq: int, x: float, y: float, z: float, yaw_deg: float, state_flags: int = 0) -> bytes:
    payload = struct.pack("<IffffB", seq, x, y, z, yaw_deg, state_flags & 0xFF)
    return _build_frame(OP_MOVE_INPUT, payload)


def encode_attack_req(combo_step: int, dir_x: float, dir_z: float) -> bytes:
    payload = struct.pack("<Bff", combo_step & 0xFF, dir_x, dir_z)
    return _build_frame(OP_ATTACK_REQ, payload)


def encode_skill_req(skill_id: int, dir_x: float, dir_z: float) -> bytes:
    payload = struct.pack("<Bff", skill_id & 0xFF, dir_x, dir_z)
    return _build_frame(OP_SKILL_REQ, payload)


def encode_chat_send(channel: int, text: str) -> bytes:
    payload = struct.pack("<B", channel & 0xFF) + _pack_str(text)
    return _build_frame(OP_CHAT_SEND, payload)


def encode_zone_transfer(zone_id: int) -> bytes:
    return _build_frame(OP_ZONE_TRANSFER, struct.pack("<B", zone_id & 0xFF))


def encode_party_req(action: int, party_id: int = 0) -> bytes:
    return _build_frame(OP_PARTY_REQ, struct.pack("<BI", action & 0xFF, party_id))


def encode_ping(client_time_ms: int) -> bytes:
    return _build_frame(OP_PING, struct.pack("<Q", client_time_ms))


# --- Server Decoder (0x0101..0x0108) ---
def decode_server_body(body: bytes) -> Dict[str, Any]:
    r = BinReader(body)
    op = r.u16()
    if op == OP_LOGIN_ACK:
        return {
            "opcode": op,
            "type": "LoginAck",
            "ok": r.u8() != 0,
            "entity_id": r.u64(),
            "zone_id": r.u8(),
            "server_tick": r.u64(),
            "hp": r.i32(),
            "max_hp": r.i32(),
            "qi": r.i32(),
            "max_qi": r.i32(),
            "level": r.u16(),
            "cultivation": r.u32(),
            "gold": r.u32(),
            "x": r.f32(),
            "y": r.f32(),
            "z": r.f32(),
            "msg": r.string(),
        }
    if op == OP_WORLD_SNAPSHOT:
        server_tick = r.u64()
        zone_id = r.u8()
        online_total = r.u16()
        cnt = r.u16()
        entities = []
        for _ in range(cnt):
            entities.append({
                "entity_id": r.u64(),
                "kind": r.u8(),
                "appearance_id": r.u8(),
                "x": r.f32(),
                "y": r.f32(),
                "z": r.f32(),
                "yaw_deg": r.f32(),
                "hp": r.i32(),
                "max_hp": r.i32(),
                "qi": r.i32(),
                "max_qi": r.i32(),
                "level": r.u16(),
                "state_flags": r.u8(),
                "party_id": r.u32(),
                "name": r.string(),
            })
        return {
            "opcode": op,
            "type": "WorldSnapshot",
            "server_tick": server_tick,
            "zone_id": zone_id,
            "online_total": online_total,
            "entities": entities,
        }
    if op == OP_COMBAT_EVENT:
        return {
            "opcode": op,
            "type": "CombatEvent",
            "attacker_id": r.u64(),
            "target_id": r.u64(),
            "skill_id": r.u8(),
            "amount": r.i32(),
            "is_crit": r.u8() != 0,
            "is_dodged": r.u8() != 0,
            "target_hp_after": r.i32(),
            "target_max_hp": r.i32(),
        }
    if op == OP_BOSS_TELEGRAPH:
        return {
            "opcode": op,
            "type": "BossTelegraph",
            "boss_id": r.u64(),
            "shape": r.u8(),
            "x": r.f32(),
            "z": r.f32(),
            "radius": r.f32(),
            "yaw_deg": r.f32(),
            "cast_ms": r.u16(),
        }
    if op == OP_CHAT_BROADCAST:
        return {
            "opcode": op,
            "type": "ChatBroadcast",
            "channel": r.u8(),
            "sender_id": r.u64(),
            "sender_name": r.string(),
            "text": r.string(),
        }
    if op == OP_SYSTEM_NOTICE:
        return {
            "opcode": op,
            "type": "SystemNotice",
            "kind": r.u8(),
            "text": r.string(),
        }
    if op == OP_PLAYER_STATS:
        return {
            "opcode": op,
            "type": "PlayerStats",
            "entity_id": r.u64(),
            "hp": r.i32(),
            "max_hp": r.i32(),
            "qi": r.i32(),
            "max_qi": r.i32(),
            "level": r.u16(),
            "cultivation": r.u32(),
            "gold": r.u32(),
            "party_id": r.u32(),
            "zone_id": r.u8(),
        }
    if op == OP_PONG:
        return {
            "opcode": op,
            "type": "Pong",
            "client_time_ms": r.u64(),
            "server_tick": r.u64(),
        }
    return {"opcode": op, "type": f"Unknown(0x{op:04x})"}


def server_meters_to_ue_cm(x: float, y: float, z: float) -> Tuple[float, float, float]:
    """Convert Rust server meters (X, Y-up, Z) to UE5 centimeters (X, Y=Z, Z=Y-up)."""
    return (x * 100.0, z * 100.0, y * 100.0)


class ShanheUeMmoClient:
    def __init__(self, host: str = "127.0.0.1", port: int = 7891, timeout: float = 3.0) -> None:
        self.host = host
        self.port = port
        self.timeout = timeout
        self.sock: Optional[socket.socket] = None
        self.seq = 0
        self.entity_id = 0

    def connect(self) -> None:
        self.sock = socket.create_connection((self.host, self.port), timeout=self.timeout)
        self.sock.settimeout(self.timeout)

    def close(self) -> None:
        if self.sock is not None:
            try:
                self.sock.close()
            finally:
                self.sock = None

    def send(self, frame: bytes) -> None:
        if self.sock is None:
            raise RuntimeError("Not connected")
        self.sock.sendall(frame)

    def _recv_exact(self, n: int) -> bytes:
        assert self.sock is not None
        chunks = bytearray()
        while len(chunks) < n:
            part = self.sock.recv(n - len(chunks))
            if not part:
                raise ConnectionError("Server closed connection")
            chunks.extend(part)
        return bytes(chunks)

    def recv_msg(self) -> Dict[str, Any]:
        hdr = self._recv_exact(4)
        body_len = struct.unpack("<I", hdr)[0]
        if body_len < 2 or body_len > MAX_FRAME_BYTES:
            raise ValueError(f"Invalid frame length: {body_len}")
        body = self._recv_exact(body_len)
        return decode_server_body(body)

    def login(self, account: str = "ue5_shenyan", display_name: str = "沈砚UE5", appearance_id: int = 0) -> Dict[str, Any]:
        self.send(encode_login_req(account, display_name, appearance_id))
        deadline = time.time() + self.timeout
        while time.time() < deadline:
            msg = self.recv_msg()
            if msg["type"] == "LoginAck":
                self.entity_id = msg["entity_id"]
                return msg
        raise TimeoutError("Timed out waiting for LoginAck")

    def ping(self) -> Tuple[int, float]:
        t0 = int(time.time() * 1000)
        self.send(encode_ping(t0))
        deadline = time.time() + self.timeout
        while time.time() < deadline:
            msg = self.recv_msg()
            if msg["type"] == "Pong":
                rtt_ms = (time.time() * 1000.0) - msg["client_time_ms"]
                return msg["server_tick"], rtt_ms
        raise TimeoutError("Timed out waiting for Pong")

    def send_move(self, x: float, y: float, z: float, yaw_deg: float, state_flags: int = 1) -> None:
        self.seq += 1
        self.send(encode_move_input(self.seq, x, y, z, yaw_deg, state_flags))

    def sync_snapshot_to_ue_editor(self, snapshot: Dict[str, Any]) -> int:
        """If running inside Unreal Editor, visualize live server entities as marker actors."""
        if not HAS_UNREAL:
            return 0
        actor_subsys = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
        existing = {a.get_actor_label(): a for a in actor_subsys.get_all_level_actors()}
        cube_mesh = unreal.EditorAssetLibrary.load_asset("/Engine/BasicShapes/Cube")
        updated = 0
        for ent in snapshot.get("entities", []):
            label = f"MMO_Live_{ent['entity_id']}_{ent['kind']}"
            ux, uy, uz = server_meters_to_ue_cm(ent["x"], ent["y"], ent["z"])
            loc = unreal.Vector(ux, uy, uz + 90.0)
            rot = unreal.Rotator(0.0, ent["yaw_deg"], 0.0)
            actor = existing.get(label)
            if actor is None:
                actor = actor_subsys.spawn_actor_from_class(unreal.StaticMeshActor, loc, rot)
                if actor is not None:
                    actor.set_actor_label(label)
                    actor.static_mesh_component.set_static_mesh(cube_mesh)
                    actor.set_actor_scale3d(unreal.Vector(0.8, 0.8, 1.8))
                    try:
                        actor.set_folder_path("MMO_LiveSync")
                    except Exception:
                        pass
            else:
                actor.set_actor_location_and_rotation(loc, rot, False, True)
            updated += 1
        return updated


def run_live_smoke(host: str = "127.0.0.1", port: int = 7891, sync_ue: bool = False) -> None:
    client = ShanheUeMmoClient(host, port)
    client.connect()
    try:
        ack = client.login()
        print(f"[UE5-MMO] LoginAck ok={ack['ok']} entity_id={ack['entity_id']} zone={ack['zone_id']} hp={ack['hp']}/{ack['max_hp']} pos=({ack['x']:.1f},{ack['y']:.1f},{ack['z']:.1f})")
        tick, rtt = client.ping()
        print(f"[UE5-MMO] Pong server_tick={tick} rtt_ms={rtt:.2f}")

        client.send_move(ack["x"] + 1.5, ack["y"], ack["z"] + 0.5, 45.0, state_flags=1)
        client.send(encode_attack_req(1, 1.0, 0.0))
        client.send(encode_chat_send(0, "山河剑行 UE 5.9 客户端联调上线!"))

        snapshots = 0
        deadline = time.time() + 1.5
        while time.time() < deadline and snapshots < 2:
            msg = client.recv_msg()
            if msg["type"] == "WorldSnapshot":
                snapshots += 1
                print(f"[UE5-MMO] Snapshot tick={msg['server_tick']} online={msg['online_total']} entities={len(msg['entities'])}")
                if sync_ue and HAS_UNREAL:
                    synced = client.sync_snapshot_to_ue_editor(msg)
                    print(f"[UE5-MMO] Synced {synced} live actors into UE 5.9 viewport")
            else:
                print(f"[UE5-MMO] Recv {msg['type']}: {msg}")
        print("UE5_MMO_LIVE_TEST_OK")
    finally:
        client.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="UE 5.9 <-> Shanhe Rust 20Hz MMO Server Live Bridge")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=7891)
    parser.add_argument("--sync-ue", action="store_true")
    args = parser.parse_args()
    run_live_smoke(args.host, args.port, args.sync_ue)
