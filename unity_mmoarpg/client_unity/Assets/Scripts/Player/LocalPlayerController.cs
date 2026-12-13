using System;
using UnityEngine;
using ShanheMMO.CameraControl;
using ShanheMMO.Net;

namespace ShanheMMO.Player
{
    /// <summary>
    /// Real-time Xianxia MMOARPG local player controller:
    /// - Camera-relative WASD + Shift sprint + directional dodge with i-frames (Q/Space)
    /// - 3-hit melee combo (Left-Click / J) + 4 martial skills (1/2/3/4)
    /// - 20Hz authoritative server input streaming + gentle drift reconciliation
    /// </summary>
    [RequireComponent(typeof(CharacterController))]
    public sealed class LocalPlayerController : MonoBehaviour
    {
        public event Action<int, float> OnSkillUsed; // skillId, cooldownSec

        public MmoNetClient Net;
        public WuxiaOrbitCamera OrbitCamera;
        public bool InputEnabled = true;

        public float WalkSpeed = 5.0f;
        public float SprintSpeed = 8.0f;
        public float DashSpeed = 14.0f;
        public float DashDuration = 0.26f;

        private CharacterController _cc;
        private Animator _anim;
        private float _verticalVel;
        private float _dashTimer;
        private Vector3 _dashDir = Vector3.forward;
        private int _comboStep;
        private float _comboResetTimer;
        private float _attackCd;
        private readonly float[] _skillCd = new float[5];
        private static readonly float[] SkillCdTotals = new[] { 1.1f, 2.5f, 4.5f, 6.0f, 10.0f };

        private float _netSendAccum;
        private uint _moveSeq;
        private byte _stateFlags;

        private void Awake()
        {
            _cc = GetComponent<CharacterController>();
            _cc.height = 1.72f;
            _cc.radius = 0.34f;
            _cc.center = new Vector3(0f, 0.86f, 0f);
            _anim = GetComponentInChildren<Animator>();
        }

        public float GetSkillCooldownRemaining(int skillId)
        {
            return (skillId >= 0 && skillId < _skillCd.Length) ? _skillCd[skillId] : 0f;
        }

        public void TeleportAuthoritative(Vector3 pos)
        {
            _cc.enabled = false;
            transform.position = pos;
            _cc.enabled = true;
            _verticalVel = 0f;
        }

        public void ReconcileServerPosition(Vector3 serverPos)
        {
            Vector3 delta = serverPos - transform.position;
            delta.y = 0f;
            float dist = delta.magnitude;
            if (dist > 4.5f)
            {
                TeleportAuthoritative(new Vector3(serverPos.x, transform.position.y, serverPos.z));
            }
            else if (dist > 1.2f)
            {
                _cc.Move(delta * Mathf.Clamp01(Time.deltaTime * 6f));
            }
        }

        private void Update()
        {
            float dt = Time.deltaTime;
            _attackCd = Mathf.Max(0f, _attackCd - dt);
            _comboResetTimer = Mathf.Max(0f, _comboResetTimer - dt);
            if (_comboResetTimer <= 0f) _comboStep = 0;
            for (int i = 0; i < _skillCd.Length; i++)
                _skillCd[i] = Mathf.Max(0f, _skillCd[i] - dt);

            Vector3 moveHoriz = Vector3.zero;
            _stateFlags = 0;

            if (InputEnabled)
            {
                float h = Input.GetAxisRaw("Horizontal");
                float v = Input.GetAxisRaw("Vertical");
                Vector3 fwd = OrbitCamera != null ? OrbitCamera.GetPlanarForward() : Vector3.forward;
                Vector3 right = OrbitCamera != null ? OrbitCamera.GetPlanarRight() : Vector3.right;
                Vector3 wish = fwd * v + right * h;
                if (wish.sqrMagnitude > 1f) wish.Normalize();

                if (_dashTimer > 0f)
                {
                    _dashTimer -= dt;
                    moveHoriz = _dashDir * DashSpeed;
                    _stateFlags = 3;
                }
                else if (wish.sqrMagnitude > 0.02f)
                {
                    bool sprinting = Input.GetKey(KeyCode.LeftShift) || Input.GetKey(KeyCode.RightShift);
                    float speed = sprinting ? SprintSpeed : WalkSpeed;
                    moveHoriz = wish * speed;
                    _stateFlags = sprinting ? (byte)2 : (byte)1;

                    Quaternion targetRot = Quaternion.LookRotation(wish, Vector3.up);
                    transform.rotation = Quaternion.Slerp(transform.rotation, targetRot, Mathf.Clamp01(dt * 14f));
                }

                // Directional Dodge / I-Frames (Q or Space)
                if ((Input.GetKeyDown(KeyCode.Q) || Input.GetKeyDown(KeyCode.Space)) && _skillCd[0] <= 0f)
                {
                    _dashDir = wish.sqrMagnitude > 0.04f ? wish.normalized : transform.forward;
                    transform.rotation = Quaternion.LookRotation(_dashDir, Vector3.up);
                    _dashTimer = DashDuration;
                    TriggerSkill(0, _dashDir);
                }

                // 3-hit Melee Combo (LMB while mouse-captured, or J anytime)
                bool wantAttack = Input.GetKeyDown(KeyCode.J) ||
                    (Input.GetMouseButtonDown(0) && OrbitCamera != null && OrbitCamera.IsMouseCaptured);
                if (wantAttack && _attackCd <= 0f)
                {
                    _comboStep = (_comboStep % 3) + 1;
                    _comboResetTimer = 1.15f;
                    _attackCd = 0.34f;
                    _stateFlags = (byte)(3 + _comboStep);
                    Vector3 aimDir = wish.sqrMagnitude > 0.04f ? wish.normalized : transform.forward;
                    transform.rotation = Quaternion.LookRotation(aimDir, Vector3.up);
                    if (Net != null) Net.SendAttack((byte)_comboStep, aimDir);
                    if (OrbitCamera != null) OrbitCamera.AddShake(0.06f);
                }

                // 4 Xianxia Martial Skills (1..4)
                if (Input.GetKeyDown(KeyCode.Alpha1)) TriggerSkill(1, transform.forward);
                if (Input.GetKeyDown(KeyCode.Alpha2)) TriggerSkill(2, transform.forward);
                if (Input.GetKeyDown(KeyCode.Alpha3)) TriggerSkill(3, transform.forward);
                if (Input.GetKeyDown(KeyCode.Alpha4)) TriggerSkill(4, transform.forward);
            }

            if (_cc.isGrounded && _verticalVel < 0f) _verticalVel = -2f;
            _verticalVel -= 22f * dt;
            Vector3 motion = moveHoriz + Vector3.up * _verticalVel;
            _cc.Move(motion * dt);
            if (transform.position.y < -2f)
                TeleportAuthoritative(new Vector3(transform.position.x, 0.2f, transform.position.z));

            if (_anim != null)
            {
                _anim.SetFloat("Speed", moveHoriz.magnitude);
            }

            // Stream 20Hz authoritative move updates to Rust server
            _netSendAccum += dt;
            if (_netSendAccum >= 0.05f && Net != null && Net.IsConnected)
            {
                _netSendAccum = 0f;
                _moveSeq++;
                Net.SendMove(_moveSeq, transform.position, transform.eulerAngles.y, _stateFlags);
            }
        }

        public void TriggerSkill(int skillId, Vector3 dir)
        {
            if (skillId < 0 || skillId >= _skillCd.Length || _skillCd[skillId] > 0f) return;
            _skillCd[skillId] = SkillCdTotals[skillId];
            if (Net != null) Net.SendSkill((byte)skillId, dir);
            if (OrbitCamera != null && skillId != 3) OrbitCamera.AddShake(skillId == 4 ? 0.22f : 0.10f);
            if (OnSkillUsed != null) OnSkillUsed(skillId, SkillCdTotals[skillId]);
        }
    }
}
