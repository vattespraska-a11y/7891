using System;
using System.Collections.Generic;
using UnityEngine;
using ShanheMMO.Net;

namespace ShanheMMO.Entities
{
    /// <summary>
    /// Manages all remote MMO players, monsters, and World Bosses inside the active AOI.
    /// Smoothly interpolates 20Hz authoritative snapshots, displays floating damage/heal popups,
    /// and renders ground warning telegraph rings for World Boss AoE skills.
    /// </summary>
    public sealed class RemoteEntityManager : MonoBehaviour
    {
        public sealed class TrackedEntity
        {
            public ulong EntityId;
            public byte Kind;
            public byte AppearanceId;
            public string Name;
            public int Hp;
            public int MaxHp;
            public ushort Level;
            public GameObject Root;
            public Vector3 TargetPos;
            public float TargetYaw;
            public TextMesh NameLabel;
            public Transform HpFillBar;
        }

        private sealed class ActiveTelegraph
        {
            public GameObject RingObj;
            public float Remaining;
            public float Duration;
        }

        private sealed class FloatingText
        {
            public GameObject Obj;
            public float Remaining;
            public Vector3 Velocity;
        }

        public event Action<TrackedEntity> OnBossUpdated;

        private readonly Dictionary<ulong, TrackedEntity> _entities = new Dictionary<ulong, TrackedEntity>();
        private readonly List<ActiveTelegraph> _telegraphs = new List<ActiveTelegraph>();
        private readonly List<FloatingText> _popups = new List<FloatingText>();
        private readonly HashSet<ulong> _seenThisTick = new HashSet<ulong>();

        private static readonly string[] AppearanceResources = new[]
        {
            "Characters/shenyan",
            "Characters/linzhaowan",
            "Characters/liheng",
            "Characters/gesancheng",
            "Characters/yaoxing_dashou"
        };

        public void ClearAll()
        {
            foreach (var kv in _entities)
                if (kv.Value.Root != null) Destroy(kv.Value.Root);
            _entities.Clear();
            foreach (var t in _telegraphs)
                if (t.RingObj != null) Destroy(t.RingObj);
            _telegraphs.Clear();
            if (OnBossUpdated != null) OnBossUpdated(null);
        }

        public void ApplySnapshot(WorldSnapshotMsg snap, ulong localEntityId, Action<Vector3> onLocalServerPos)
        {
            _seenThisTick.Clear();
            TrackedEntity activeBoss = null;

            if (snap.Entities != null)
            {
                for (int i = 0; i < snap.Entities.Count; i++)
                {
                    SnapshotEntity se = snap.Entities[i];
                    if (se.EntityId == localEntityId)
                    {
                        if (onLocalServerPos != null)
                            onLocalServerPos(new Vector3(se.X, se.Y, se.Z));
                        continue;
                    }

                    _seenThisTick.Add(se.EntityId);
                    TrackedEntity te;
                    if (!_entities.TryGetValue(se.EntityId, out te))
                    {
                        te = SpawnEntity(se);
                        _entities[se.EntityId] = te;
                    }

                    te.TargetPos = new Vector3(se.X, se.Y, se.Z);
                    te.TargetYaw = se.YawDeg;
                    te.Hp = se.Hp;
                    te.MaxHp = Mathf.Max(1, se.MaxHp);
                    te.Level = se.Level;
                    te.Name = se.Name;
                    UpdateEntityOverhead(te);

                    if (te.Kind == 2 && te.Hp > 0) activeBoss = te;
                }
            }

            // Despawn entities that left our 3x3 AOI
            List<ulong> stale = null;
            foreach (var kv in _entities)
            {
                if (!_seenThisTick.Contains(kv.Key))
                {
                    if (stale == null) stale = new List<ulong>();
                    stale.Add(kv.Key);
                }
            }
            if (stale != null)
            {
                for (int i = 0; i < stale.Count; i++)
                {
                    TrackedEntity te = _entities[stale[i]];
                    if (te.Root != null) Destroy(te.Root);
                    _entities.Remove(stale[i]);
                }
            }

            if (OnBossUpdated != null) OnBossUpdated(activeBoss);
        }

        public void SpawnCombatPopup(CombatEventMsg ev, Vector3 localPlayerPos, ulong localEntityId)
        {
            Vector3 pos = localPlayerPos + Vector3.up * 2.1f;
            if (ev.TargetId != localEntityId)
            {
                TrackedEntity te;
                if (_entities.TryGetValue(ev.TargetId, out te) && te.Root != null)
                    pos = te.Root.transform.position + Vector3.up * (te.Kind == 2 ? 3.2f : 2.1f);
            }

            GameObject obj = new GameObject("DmgPopup");
            obj.transform.position = pos + new Vector3(UnityEngine.Random.Range(-0.35f, 0.35f), 0f, 0f);
            TextMesh tm = obj.AddComponent<TextMesh>();
            tm.anchor = TextAnchor.MiddleCenter;
            tm.alignment = TextAlignment.Center;
            tm.characterSize = ev.IsCrit ? 0.14f : 0.10f;
            tm.fontSize = 36;
            if (ev.IsDodged)
            {
                tm.text = "闪避";
                tm.color = new Color(0.55f, 0.92f, 1.0f);
            }
            else if (ev.Amount < 0)
            {
                tm.text = "+" + (-ev.Amount);
                tm.color = new Color(0.42f, 0.96f, 0.58f);
            }
            else
            {
                tm.text = (ev.IsCrit ? "暴击 -" : "-") + ev.Amount;
                tm.color = ev.IsCrit ? new Color(1.0f, 0.82f, 0.25f) : new Color(1.0f, 0.36f, 0.30f);
            }

            _popups.Add(new FloatingText
            {
                Obj = obj,
                Remaining = 0.85f,
                Velocity = new Vector3(0f, 1.45f, 0f)
            });
        }

        public void SpawnBossTelegraph(BossTelegraphMsg msg)
        {
            GameObject disc = GameObject.CreatePrimitive(PrimitiveType.Cylinder);
            disc.name = "BossTelegraphRing";
            Destroy(disc.GetComponent<Collider>());
            disc.transform.position = new Vector3(msg.X, 0.06f, msg.Z);
            disc.transform.localScale = new Vector3(msg.Radius * 2f, 0.02f, msg.Radius * 2f);
            Renderer r = disc.GetComponent<Renderer>();
            if (r != null)
            {
                Material mat = new Material(Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard"));
                mat.color = new Color(0.95f, 0.16f, 0.14f, 0.55f);
                r.material = mat;
            }
            float dur = Mathf.Max(0.25f, msg.CastMs / 1000f);
            _telegraphs.Add(new ActiveTelegraph { RingObj = disc, Remaining = dur, Duration = dur });
        }

        private TrackedEntity SpawnEntity(SnapshotEntity se)
        {
            GameObject root = new GameObject("Entity_" + se.EntityId + "_" + se.Name);
            root.transform.position = new Vector3(se.X, se.Y, se.Z);
            root.transform.rotation = Quaternion.Euler(0f, se.YawDeg, 0f);

            int idx = Mathf.Clamp(se.AppearanceId, 0, AppearanceResources.Length - 1);
            GameObject prefab = Resources.Load<GameObject>(AppearanceResources[idx]);
            GameObject visual;
            if (prefab != null)
            {
                visual = Instantiate(prefab, root.transform);
                visual.transform.localPosition = Vector3.zero;
                visual.transform.localRotation = Quaternion.identity;
            }
            else
            {
                visual = GameObject.CreatePrimitive(PrimitiveType.Capsule);
                visual.transform.SetParent(root.transform, false);
                visual.transform.localPosition = new Vector3(0f, 0.9f, 0f);
                Destroy(visual.GetComponent<Collider>());
                Renderer r = visual.GetComponent<Renderer>();
                if (r != null)
                {
                    Material mat = new Material(Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard"));
                    mat.color = se.Kind == 2 ? new Color(0.58f, 0.12f, 0.16f) :
                        (se.Kind == 1 ? new Color(0.68f, 0.42f, 0.24f) : new Color(0.22f, 0.42f, 0.72f));
                    r.material = mat;
                }
            }

            if (se.Kind == 2)
                root.transform.localScale = Vector3.one * 1.48f;

            // Overhead Nameplate + HP Bar
            GameObject plate = new GameObject("Nameplate");
            plate.transform.SetParent(root.transform, false);
            plate.transform.localPosition = new Vector3(0f, se.Kind == 2 ? 2.45f : 2.15f, 0f);
            TextMesh tm = plate.AddComponent<TextMesh>();
            tm.anchor = TextAnchor.MiddleCenter;
            tm.alignment = TextAlignment.Center;
            tm.characterSize = 0.08f;
            tm.fontSize = 32;
            tm.color = se.Kind == 2 ? new Color(1f, 0.80f, 0.28f) :
                (se.Kind == 1 ? new Color(1f, 0.56f, 0.45f) : new Color(0.84f, 0.95f, 1f));

            GameObject bar = GameObject.CreatePrimitive(PrimitiveType.Quad);
            bar.name = "HpBar";
            Destroy(bar.GetComponent<Collider>());
            bar.transform.SetParent(plate.transform, false);
            bar.transform.localPosition = new Vector3(0f, -0.24f, 0f);
            bar.transform.localScale = new Vector3(1.1f, 0.10f, 1f);
            Renderer br = bar.GetComponent<Renderer>();
            if (br != null)
            {
                Material bm = new Material(Shader.Find("Unlit/Color") ?? Shader.Find("Standard"));
                bm.color = se.Kind == 0 ? new Color(0.26f, 0.82f, 0.46f) : new Color(0.88f, 0.22f, 0.20f);
                br.material = bm;
            }

            var te = new TrackedEntity
            {
                EntityId = se.EntityId,
                Kind = se.Kind,
                AppearanceId = se.AppearanceId,
                Name = se.Name,
                Hp = se.Hp,
                MaxHp = Mathf.Max(1, se.MaxHp),
                Level = se.Level,
                Root = root,
                TargetPos = root.transform.position,
                TargetYaw = se.YawDeg,
                NameLabel = tm,
                HpFillBar = bar.transform
            };
            UpdateEntityOverhead(te);
            return te;
        }

        private static void UpdateEntityOverhead(TrackedEntity te)
        {
            if (te.NameLabel != null)
            {
                string tag = te.Kind == 2 ? "[世界首领] " : (te.Kind == 1 ? "[Lv." + te.Level + "] " : "Lv." + te.Level + " ");
                te.NameLabel.text = tag + te.Name;
            }
            if (te.HpFillBar != null)
            {
                float ratio = Mathf.Clamp01((float)te.Hp / Mathf.Max(1, te.MaxHp));
                te.HpFillBar.localScale = new Vector3(1.1f * ratio, 0.10f, 1f);
            }
        }

        private void Update()
        {
            float dt = Time.deltaTime;
            Camera mainCam = Camera.main;

            foreach (var kv in _entities)
            {
                TrackedEntity te = kv.Value;
                if (te.Root == null) continue;
                te.Root.transform.position = Vector3.Lerp(te.Root.transform.position, te.TargetPos, Mathf.Clamp01(dt * 12f));
                Quaternion wantRot = Quaternion.Euler(0f, te.TargetYaw, 0f);
                te.Root.transform.rotation = Quaternion.Slerp(te.Root.transform.rotation, wantRot, Mathf.Clamp01(dt * 12f));
                if (mainCam != null && te.NameLabel != null)
                    te.NameLabel.transform.rotation = mainCam.transform.rotation;
            }

            for (int i = _telegraphs.Count - 1; i >= 0; i--)
            {
                ActiveTelegraph t = _telegraphs[i];
                t.Remaining -= dt;
                if (t.Remaining <= 0f)
                {
                    if (t.RingObj != null) Destroy(t.RingObj);
                    _telegraphs.RemoveAt(i);
                }
                else if (t.RingObj != null)
                {
                    float pulse = 0.85f + 0.15f * Mathf.Sin(Time.time * 18f);
                    Vector3 s = t.RingObj.transform.localScale;
                    t.RingObj.transform.localScale = new Vector3(s.x, 0.02f * pulse, s.z);
                }
            }

            for (int i = _popups.Count - 1; i >= 0; i--)
            {
                FloatingText ft = _popups[i];
                ft.Remaining -= dt;
                if (ft.Remaining <= 0f)
                {
                    if (ft.Obj != null) Destroy(ft.Obj);
                    _popups.RemoveAt(i);
                }
                else if (ft.Obj != null)
                {
                    ft.Obj.transform.position += ft.Velocity * dt;
                    if (mainCam != null) ft.Obj.transform.rotation = mainCam.transform.rotation;
                }
            }
        }
    }
}
