"""Procedural, physically-motivated animation for MakeHuman "game_engine" rigs.

Every clip is computed per frame in Python and written as keyframes, so the same
code animates any body shape the character builder produces:

  * legs use an analytic two-bone IK: stance feet stay planted on the ground
    (heel strike -> foot flat -> roll over the ball -> toe off), swing feet follow
    Hermite curves, so there is no foot sliding at the authored speed
  * the pelvis height is limited per frame by what both legs can reach, which
    gives the natural double-support dip of a real gait for free
  * spine counter-rotation, pelvic obliquity, lateral sway, head stabilisation,
    opposite arm swing and relaxed finger curl are layered on top
  * reaching / handing over / hands-on-hips use the same two-bone IK for arms

Rotations are written as deltas about the *rest pose* world axes (X = the
character's left, -Y = forward, Z = up), applied in the parent's posed frame;
this keeps every authored number readable regardless of bone rolls.

Clips (Godot side, see scripts/npc/avatar.gd): idle, walk, walk_slow, reach_low,
reach_mid, reach_high, give, talk, look_around, angry.
"""
import math

import bpy
from mathutils import Matrix, Quaternion, Vector

FPS = 30
X = Vector((1, 0, 0))
Y = Vector((0, 1, 0))
Z = Vector((0, 0, 1))
FWD = Vector((0, -1, 0))
ID = Quaternion()
FINGERS = ("thumb", "index", "middle", "ring", "pinky")


def rq(axis, deg):
    return Quaternion(axis, math.radians(deg))


def smooth(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3 - 2 * t)


def ease_io(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * t * (t * (6 * t - 15) + 10)


def env(t, a, b, c, d):
    """0 before a, rises to 1 at b, holds to c, falls to 0 at d (smooth)."""
    if t <= a or t >= d:
        return 0.0
    if t < b:
        return ease_io((t - a) / (b - a))
    if t <= c:
        return 1.0
    return 1.0 - ease_io((t - c) / (d - c))


def hermite(p0, m0, p1, m1, s):
    s2, s3 = s * s, s * s * s
    return (2 * s3 - 3 * s2 + 1) * p0 + (s3 - 2 * s2 + s) * m0 + (-2 * s3 + 3 * s2) * p1 + (s3 - s2) * m1


def lerp(a, b, t):
    return a + (b - a) * t


class Skeleton:
    """Rest data + forward kinematics for the delta-rotation scheme."""

    def __init__(self, arm_obj, ground_z=0.0):
        self.obj = arm_obj
        self.ground = ground_z
        self.rest = {}
        order = []
        bones = arm_obj.data.bones

        def visit(b):
            order.append(b.name)
            for c in b.children:
                visit(c)
        for b in bones:
            if b.parent is None:
                visit(b)
        self.order = order
        for b in bones:
            self.rest[b.name] = {
                "q": b.matrix_local.to_quaternion(),
                "head": b.head_local.copy(),
                "tail": b.tail_local.copy(),
                "parent": b.parent.name if b.parent else None,
            }
        self.has = set(self.rest)
        r = self.rest
        self.leg_len = {}
        for s in "lr":
            l1 = (r[f"calf_{s}"]["head"] - r[f"thigh_{s}"]["head"]).length
            l2 = (r[f"foot_{s}"]["head"] - r[f"calf_{s}"]["head"]).length
            self.leg_len[s] = (l1, l2)
        self.arm_len = {}
        for s in "lr":
            l1 = (r[f"lowerarm_{s}"]["head"] - r[f"upperarm_{s}"]["head"]).length
            l2 = (r[f"hand_{s}"]["head"] - r[f"lowerarm_{s}"]["head"]).length
            self.arm_len[s] = (l1, l2)
        self._foot_geometry()
        self._hand_geometry()

    # -------------------------------------------------------------- measurements
    def _foot_geometry(self):
        """Heel and ball contact points (rest, armature space) from the skinned meshes."""
        self.heel, self.ball = {}, {}
        r = self.rest
        meshes = [o for o in self.obj.children if o.type == "MESH"]
        for s in "lr":
            ankle = r[f"foot_{s}"]["head"]
            sign = 1 if s == "l" else -1
            pts = []
            for o in meshes:
                mw = o.matrix_world
                for v in o.data.vertices:
                    p = mw @ v.co
                    if p.z < ankle.z * 0.6 and (p.x * sign) > 0 and abs(p.x - ankle.x) < 0.09:
                        pts.append(p)
            if pts:
                back = max(p.y for p in pts)
                low = min(p.z for p in pts)
            else:
                back, low = ankle.y + 0.06, 0.0
            self.heel[s] = Vector((ankle.x, back - 0.025, low))
            b = r[f"ball_{s}"]["head"]
            self.ball[s] = Vector((b.x, b.y, low))
        self.sole = min(self.heel["l"].z, self.heel["r"].z)

    def _hand_geometry(self):
        """Palm side direction per hand (rest), used for finger curl."""
        r = self.rest
        self.palm_side = {}
        for s in "lr":
            d1 = (r[f"middle_01_{s}"]["tail"] - r[f"middle_01_{s}"]["head"]).normalized()
            d3 = (r[f"middle_03_{s}"]["tail"] - r[f"middle_03_{s}"]["head"]).normalized()
            side = d3 - d1
            side = (side - d1 * side.dot(d1))
            if side.length < 1e-4:
                side = Vector((0, 0, -1))
            self.palm_side[s] = side.normalized()

    # ---------------------------------------------------------------------- FK
    def fk(self, pose):
        """pose: {"q": {bone: Quaternion}, "t": Vector pelvis translation}.
        Returns (W, P): accumulated world deltas and posed head positions."""
        W, P = {}, {}
        q = pose["q"]
        r = self.rest
        for n in self.order:
            par = r[n]["parent"]
            if par is None:
                W[n] = q.get(n, ID)
                P[n] = r[n]["head"].copy()
                continue
            wp = W[par]
            P[n] = P[par] + wp @ (r[n]["head"] - r[par]["head"])
            if n == "pelvis":
                P[n] = P[n] + pose["t"]
            W[n] = wp @ q.get(n, ID)
        return W, P

    def set_world(self, pose, W, bone, wq):
        """Make the bone's accumulated delta equal to wq (given parents in W)."""
        par = self.rest[bone]["parent"]
        pose["q"][bone] = W[par].inverted() @ wq
        W[bone] = wq

    # ---------------------------------------------------------------------- IK
    def two_bone(self, pose, upper, lower, end, target, pole, base_upper=ID, base_lower=ID):
        """Analytic two-bone IK. Swings from the base pose so twist is inherited."""
        r = self.rest
        W, P = self.fk(pose)
        H = P[upper]
        l1 = (r[lower]["head"] - r[upper]["head"]).length
        l2 = (r[end]["head"] - r[lower]["head"]).length
        dv = target - H
        d = min(max(dv.length, abs(l1 - l2) + 1e-4), (l1 + l2) * 0.9995)
        u = dv.normalized()
        ca = (l1 * l1 + d * d - l2 * l2) / (2 * l1 * d)
        a = math.acos(min(max(ca, -1.0), 1.0))
        v = pole - u * pole.dot(u)
        v = v.normalized() if v.length > 1e-6 else Vector((0, 0, 1))
        K = H + (u * math.cos(a) + v * math.sin(a)) * l1
        A = H + u * d
        par = r[upper]["parent"]
        wp = W[par]
        w_up0 = wp @ base_upper
        cur = w_up0 @ (r[lower]["head"] - r[upper]["head"]).normalized()
        w_up = cur.rotation_difference((K - H).normalized()) @ w_up0
        pose["q"][upper] = wp.inverted() @ w_up
        w_lo0 = w_up @ base_lower
        cur2 = w_lo0 @ (r[end]["head"] - r[lower]["head"]).normalized()
        w_lo = cur2.rotation_difference((A - K).normalized()) @ w_lo0
        pose["q"][lower] = w_up.inverted() @ w_lo
        return w_lo

    def leg(self, pose, s, ankle, foot_w, toe_bend=0.0, pole=None):
        """Place the ankle; foot_w is the foot's world delta; toe_bend (deg) keeps
        the toes on the ground while the heel is up."""
        W, _ = self.fk(pose)
        if pole is None:
            pole = W["pelvis"] @ Vector((0.12 if s == "l" else -0.12, -1, 0))
        w_calf = self.two_bone(pose, f"thigh_{s}", f"calf_{s}", f"foot_{s}", ankle, pole)
        pose["q"][f"foot_{s}"] = w_calf.inverted() @ foot_w
        if f"ball_{s}" in self.has:
            pose["q"][f"ball_{s}"] = rq(X, -toe_bend)

    def ankle_from_pivot(self, s, pivot_world, pivot_rest, foot_w):
        return pivot_world + foot_w @ (self.rest[f"foot_{s}"]["head"] - pivot_rest)

    def arm(self, pose, s, wrist, pole, base):
        """Arm IK on top of the relaxed base arm pose (base: dict of deltas)."""
        self.two_bone(pose, f"upperarm_{s}", f"lowerarm_{s}", f"hand_{s}", wrist, pole,
                      base.get(f"upperarm_{s}", ID), base.get(f"lowerarm_{s}", ID))

    def look_at(self, pose, point, weight=1.0, up_bias=0.0):
        """Turn neck + head toward a world point."""
        W, P = self.fk(pose)
        d = point - P["head"]
        if d.length < 1e-4:
            return
        d.normalize()
        # yaw / pitch in the character frame
        yaw = math.atan2(d.x, -d.y)
        pitch = math.asin(max(-1.0, min(1.0, d.z))) + up_bias
        cur = W["neck_01"]
        fwd = cur @ FWD
        cyaw = math.atan2(fwd.x, -fwd.y)
        cpitch = math.asin(max(-1.0, min(1.0, fwd.z)))
        dy = (yaw - cyaw) * weight
        dp = (pitch - cpitch) * weight
        pose["q"]["neck_01"] = pose["q"].get("neck_01", ID) @ Quaternion(Z, dy * 0.35) @ Quaternion(X, -dp * 0.3)
        W, P = self.fk(pose)
        self.set_world(pose, W, "head", Quaternion(Z, dy * 0.65) @ Quaternion(X, -dp * 0.7) @ W["head"])

    # ------------------------------------------------------------------ fingers
    def curl(self, pose, s, amount, thumb=None, spread=0.0):
        """Relaxed (amount ~0.25) to fist (1.0) finger curl."""
        r = self.rest
        side = self.palm_side[s]
        thumb = amount * 0.6 if thumb is None else thumb
        for f in FINGERS:
            for i, k in enumerate(("01", "02", "03")):
                b = f"{f}_{k}_{s}"
                if b not in self.has:
                    continue
                d = (r[b]["tail"] - r[b]["head"]).normalized()
                axis = d.cross(side)
                if axis.length < 1e-5:
                    continue
                axis.normalize()
                if f == "thumb":
                    deg = (10, 22, 18)[i] * thumb / 0.6 * 0.6
                else:
                    deg = (62, 85, 55)[i] * amount
                    if i == 0 and spread:
                        sp = {"index": -1, "middle": -0.3, "ring": 0.4, "pinky": 1}[f]
                        pose["q"][b] = Quaternion(side, math.radians(spread * sp * (1 if s == "l" else -1)))
                pose["q"][b] = Quaternion(axis, math.radians(deg)) @ pose["q"].get(b, ID)


# =========================================================================== style
DEFAULT_STYLE = {
    "arm_swing": 13.0,      # deg, upper arm swing amplitude
    "hip_sway": 0.022,      # m, lateral pelvis sway while walking
    "pelvis_yaw": 5.0,      # deg
    "pelvis_roll": 3.5,     # deg (swing side drop)
    "lean": 2.5,            # deg forward lean while walking
    "step_width": 0.085,    # m, ankle |x| while walking
    "stand_width": 0.115,   # m, ankle |x| standing
    "toe_out": 7.0,         # deg
    "arm_down": 0.0,        # extra adduction (deg) for slim builds
    "arm_out": 0.0,         # extra abduction (deg) for heavy builds / bulky clothes
    "speed": 1.0,           # cadence multiplier (older = slower)
    "bounce": 1.0,
}


class Animator:
    def __init__(self, skel, style=None):
        self.k = skel
        self.st = dict(DEFAULT_STYLE)
        if style:
            self.st.update(style)
        r = skel.rest
        self.hip_h = r["thigh_l"]["head"].z
        # arm hinge axes from the rest pose
        self.elbow_axis = {}
        for s in "lr":
            u = (r[f"lowerarm_{s}"]["head"] - r[f"upperarm_{s}"]["head"]).normalized()
            f = (r[f"hand_{s}"]["head"] - r[f"lowerarm_{s}"]["head"]).normalized()
            self.elbow_axis[s] = u.cross(f).normalized()
        self.rest_bend = {}
        for s in "lr":
            u = (r[f"lowerarm_{s}"]["head"] - r[f"upperarm_{s}"]["head"]).normalized()
            f = (r[f"hand_{s}"]["head"] - r[f"lowerarm_{s}"]["head"]).normalized()
            self.rest_bend[s] = math.degrees(u.angle(f))
        up = (r["lowerarm_l"]["head"] - r["upperarm_l"]["head"]).normalized()
        self.a_pose = math.degrees(math.atan2(up.x, -up.z))

    # ------------------------------------------------------------- base poses
    def new_pose(self):
        return {"q": {}, "t": Vector((0, 0, 0))}

    def relaxed_arms(self, pose, swing_l=0.0, swing_r=0.0, bend_l=14.0, bend_r=14.0, out_l=0.0, out_r=0.0):
        """Arms hanging by the sides. swing: deg forward(+)/back(-); bend: elbow deg."""
        st = self.st
        for s, sw, bend, out in (("l", swing_l, bend_l, out_l), ("r", swing_r, bend_r, out_r)):
            sign = 1 if s == "l" else -1
            hang = 9.0 + st["arm_out"] - st["arm_down"] + out
            add = (self.a_pose - hang) * sign
            q_up = rq(X, -sw) @ rq(Y, add) @ rq(Z, -6 * sign)
            pose["q"][f"upperarm_{s}"] = q_up
            pose["q"][f"lowerarm_{s}"] = Quaternion(self.elbow_axis[s], math.radians(-(self.rest_bend[s] - bend)))
            pose["q"][f"hand_{s}"] = rq(X, 4)
        return pose

    def hang_world(self, pose, s, weight):
        """Re-aim the upper arm so it keeps its upright-relaxed world direction
        (gravity) while the torso bends."""
        if weight <= 0.0:
            return
        W, _ = self.k.fk(pose)
        q_rel = pose["q"][f"upperarm_{s}"]
        q_world = W[f"clavicle_{s}"].inverted() @ q_rel
        pose["q"][f"upperarm_{s}"] = q_rel.slerp(q_world, min(weight, 1.0))

    def arm_base(self):
        p = self.new_pose()
        self.relaxed_arms(p)
        return {k: v for k, v in p["q"].items() if k.startswith(("upperarm", "lowerarm"))}

    def stand(self, pose, shift=0.0, width=None, toe_out=None, breathe=0.0, knee=0.012):
        """Standing pose with planted feet. shift: lateral weight shift (-1..1)."""
        k = self.k
        st = self.st
        width = st["stand_width"] if width is None else width
        toe = st["toe_out"] if toe_out is None else toe_out
        pose["t"] = Vector((0.018 * shift, 0.0, -knee))
        pose["q"]["pelvis"] = rq(Y, -2.2 * shift) @ rq(X, 1.0)
        for i, b in enumerate(("spine_01", "spine_02", "spine_03")):
            pose["q"][b] = rq(Y, 0.9 * shift) @ rq(X, (-0.6 + breathe * 0.9) * (1 if i else 0.5))
        pose["q"]["neck_01"] = rq(X, -1.0)
        pose["q"]["head"] = rq(Y, 0.8 * shift)
        for s in "lr":
            sign = 1 if s == "l" else -1
            fw = rq(Z, toe * sign)
            a0 = k.rest[f"foot_{s}"]["head"]
            k.leg(pose, s, Vector((width * sign, a0.y - 0.01, a0.z)), fw)
        return pose

    # ----------------------------------------------------------------- clips
    def clip_idle(self, n):
        out = []
        for f in range(n):
            t = f / n
            p = self.new_pose()
            shift = 0.55 * math.sin(2 * math.pi * t) + 0.12 * math.sin(6 * math.pi * t + 1.0)
            br = math.sin(2 * math.pi * 4 * t)
            self.relaxed_arms(p, 1.5 * math.sin(2 * math.pi * t + 0.6), 1.5 * math.sin(2 * math.pi * t + 2.2),
                              14 + 1.5 * br, 14 - 1.2 * br)
            self.stand(p, shift=shift, breathe=br)
            p["q"]["head"] = p["q"]["head"] @ rq(Z, 4 * math.sin(2 * math.pi * 2 * t + 0.4)) @ rq(X, 1.5 * math.sin(2 * math.pi * 3 * t))
            for s in "lr":
                self.k.curl(p, s, 0.24 + 0.02 * br)
            out.append(p)
        return out

    def clip_walk(self, n, stride):
        """In-place walk cycle; n frames per cycle covering `stride` metres."""
        k, st = self.k, self.st
        S = stride
        STANCE, HS_END, HEEL_OFF = 0.62, 0.10, 0.40
        th_hs, th_to = -13.0, 36.0
        best = None
        for i in range(17):
            y_hs = -0.5 * S * STANCE + 0.03 * i - 0.06
            frames, zs = self._walk_feet(n, S, STANCE, HS_END, HEEL_OFF, th_hs, th_to, y_hs)
            score = min(zs) + 0.5 * (sum(zs) / n)
            if best is None or score > best[0]:
                best = (score, y_hs, frames, zs)
        _, y_hs, frames, zs = best
        self.walk_info = (round(y_hs, 3), round(min(zs), 3), round(max(zs), 3))
        zs = _periodic_erode(zs, 2)
        zs = _periodic_gauss(zs, 1.3)
        out = []
        for f in range(n):
            ph = f / n
            pose = self._walk_upper(ph, stride)
            pose["t"].z = zs[f]
            for s in "lr":
                ankle, fw, toe_bend = frames[f][s]
                self.k.leg(pose, s, ankle, fw, toe_bend)
            self._walk_head(pose)
            for s in "lr":
                k.curl(pose, s, 0.22)
            out.append(pose)
        return out

    def _walk_feet(self, n, S, STANCE, HS_END, HEEL_OFF, th_hs, th_to, y_hs):
        k, st = self.k, self.st
        frames, zs = [], []
        for f in range(n):
            ph = f / n
            res = {}
            for s, off in (("l", 0.0), ("r", 0.5)):
                phi = (ph + off) % 1.0
                sign = 1 if s == "l" else -1
                x = st["step_width"] * sign
                toe = rq(Z, st["toe_out"] * sign)
                heel_r = Vector((k.rest[f"foot_{s}"]["head"].x, k.heel[s].y, k.sole))
                ball_r = Vector((k.rest[f"foot_{s}"]["head"].x, k.ball[s].y, k.sole))
                res[s] = self._foot(s, phi, S, STANCE, HS_END, HEEL_OFF, th_hs, th_to, x, y_hs,
                                    ball_r.y - heel_r.y, heel_r, ball_r, toe)
            frames.append(res)
            pose = self._walk_upper(ph, S)
            W, P = k.fk(pose)
            allowed = 1e9
            for s in "lr":
                ankle = res[s][0]
                H = P[f"thigh_{s}"]
                l1, l2 = k.leg_len[s]
                L = (l1 + l2) * 0.985
                dxy = math.hypot(ankle.x - H.x, ankle.y - H.y)
                allowed = min(allowed, ankle.z + math.sqrt(max(L * L - dxy * dxy, 0.0)) - H.z)
            design = -0.012 * st["bounce"] + 0.010 * st["bounce"] * math.cos(4 * math.pi * (ph - 0.27))
            zs.append(min(design, allowed))
        return frames, zs

    def _foot(self, s, phi, S, STANCE, HS_END, HEEL_OFF, th_hs, th_to, x, y_hs, hb, heel_r, ball_r, toe):
        k = self.k
        z = k.sole

        def stance(ph):
            heel_y = y_hs + S * ph
            if ph < HS_END:
                th = th_hs * (1 - ease_io(ph / HS_END))
                fw = toe @ rq(X, th)
                return k.ankle_from_pivot(s, Vector((x, heel_y, z)), heel_r, fw), fw, 0.0
            if ph < HEEL_OFF:
                fw = toe
                return k.ankle_from_pivot(s, Vector((x, heel_y, z)), heel_r, fw), fw, 0.0
            u = (ph - HEEL_OFF) / (STANCE - HEEL_OFF)
            th = th_to * (u ** 1.6)
            fw = toe @ rq(X, th)
            return k.ankle_from_pivot(s, Vector((x, heel_y + hb, z)), ball_r, fw), fw, th

        if phi < STANCE:
            return stance(phi)
        s_ = (phi - STANCE) / (1 - STANCE)
        a0, _, _ = stance(STANCE - 1e-4)
        a1, _, _ = stance(1e-4)
        e = 1e-3
        v0 = (stance(STANCE - 1e-4)[0] - stance(STANCE - 1e-4 - e)[0]) / e * (1 - STANCE)
        v1 = (stance(2 * e)[0] - stance(e)[0]) / e * (1 - STANCE) * 0.3
        ank = Vector((
            x,
            hermite(a0.y, v0.y, a1.y, v1.y, s_),
            hermite(a0.z, v0.z * 0.6, a1.z, 0.0, s_),
        ))
        lift = 0.075 * math.sin(math.pi * min(1.0, s_ ** 0.8)) ** 1.3
        ank.z += lift
        if s_ < 0.35:
            th = lerp(th_to, 8.0, ease_io(s_ / 0.35))
        else:
            th = lerp(8.0, th_hs, ease_io((s_ - 0.35) / 0.6))
        toe_bend = th_to * (1 - ease_io(min(1.0, s_ / 0.3)))
        fw = toe @ rq(X, th)
        return ank, fw, toe_bend

    def _walk_upper(self, ph, stride):
        st = self.st
        c, s2 = math.cos(2 * math.pi * ph), math.sin(2 * math.pi * ph)
        p = self.new_pose()
        p["t"] = Vector((st["hip_sway"] * s2, 0.0, 0.0))
        yaw = -st["pelvis_yaw"] * c
        roll = -st["pelvis_roll"] * s2
        p["q"]["pelvis"] = rq(Z, yaw) @ rq(Y, roll) @ rq(X, st["lean"])
        for i, b in enumerate(("spine_01", "spine_02", "spine_03")):
            p["q"][b] = rq(Z, -yaw * 0.53) @ rq(Y, -roll * 0.33) @ rq(X, -st["lean"] * 0.25
                                                                       + 0.8 * math.cos(4 * math.pi * (ph - 0.3)))
        sw = st["arm_swing"]
        # left arm forward when the right leg is forward (ph = 0.5)
        al = -sw * c + 3.0
        ar = sw * c + 3.0
        self.relaxed_arms(p, al, ar, 16 + 0.55 * max(al, 0), 16 + 0.55 * max(ar, 0))
        return p

    def _walk_head(self, pose):
        k = self.k
        W, P = k.fk(pose)
        f = W["spine_03"] @ FWD
        yaw = math.atan2(f.x, -f.y)
        k.set_world(pose, W, "neck_01", Quaternion(Z, -yaw * 0.5) @ W["spine_03"] @ rq(X, -2))
        W, P = k.fk(pose)
        # keep the head level and looking along the path
        k.set_world(pose, W, "head", rq(X, 4))

    def _reach(self, n, target, crouch=0.0, bend=0.0, hand="r", rise=0.0):
        """Reach to `target` (wrist, world) with one hand, take, bring back."""
        k = self.k
        base = self.arm_base()
        out = []
        for f in range(n):
            t = f / (n - 1)
            w = env(t, 0.06, 0.38, 0.55, 0.9)
            grab = env(t, 0.33, 0.42, 0.62, 0.92)
            p = self.new_pose()
            self.relaxed_arms(p)
            self.stand(p, shift=-0.35 * w if hand == "r" else 0.35 * w)
            # crouch / bend toward low targets, rise on toes for high ones
            if crouch or bend:
                p["t"] = p["t"] + Vector((0, 0.10 * crouch * w, -0.36 * crouch * w))
                p["q"]["pelvis"] = rq(X, (28 * crouch + 18 * bend) * w) @ p["q"]["pelvis"]
                for b in ("spine_01", "spine_02", "spine_03"):
                    p["q"][b] = rq(X, (8 * crouch + 9 * bend) * w) @ p["q"][b]
                for s in "lr":
                    sign = 1 if s == "l" else -1
                    fw = rq(Z, self.st["toe_out"] * sign)
                    a0 = k.rest[f"foot_{s}"]["head"]
                    k.leg(p, s, Vector((self.st["stand_width"] * sign, a0.y - 0.01, a0.z)), fw,
                          pole=Vector((0.35 * sign, -1, 0.0)))
            if crouch or bend:
                # arms hang with gravity, not with the bent torso
                other = "l" if hand == "r" else "r"
                self.hang_world(p, other, 0.9 * w)
                self.hang_world(p, hand, 0.9 * w)
            if rise:
                p["t"] = p["t"] + Vector((0, 0, 0.035 * rise * w))
                for s in "lr":
                    sign = 1 if s == "l" else -1
                    th = 22 * rise * w
                    fw = rq(Z, self.st["toe_out"] * sign) @ rq(X, th)
                    ball = Vector((self.st["stand_width"] * sign, k.ball[s].y - 0.01, k.sole))
                    ball_r = Vector((k.rest[f"foot_{s}"]["head"].x, k.ball[s].y, k.sole))
                    k.leg(p, s, k.ankle_from_pivot(s, ball, ball_r, fw), fw, th)
            W, P = k.fk(p)
            # hand path: from the relaxed wrist toward the target, slightly arched
            rest_wrist = P[f"hand_{hand}"]
            tgt = rest_wrist.lerp(target, w) + Vector((0, 0, 0.06 * math.sin(math.pi * w)))
            sign = 1 if hand == "l" else -1
            k.arm(p, hand, tgt, Vector((0.5 * sign, 0.35, -1.0)), base)
            k.curl(p, hand, lerp(0.24, 0.85, grab), thumb=lerp(0.15, 0.7, grab))
            other = "l" if hand == "r" else "r"
            k.curl(p, other, 0.24)
            k.look_at(p, target, weight=0.85 * env(t, 0.02, 0.3, 0.7, 0.95))
            out.append(p)
        return out

    def clip_give(self, n):
        k = self.k
        base = self.arm_base()
        out = []
        for f in range(n):
            t = f / (n - 1)
            w = env(t, 0.05, 0.32, 0.62, 0.92)
            p = self.new_pose()
            self.relaxed_arms(p)
            self.stand(p, shift=-0.2 * w)
            W, P = k.fk(p)
            tgt = P["hand_r"].lerp(Vector((-0.08, -0.46, 1.05)), w)
            k.arm(p, "r", tgt, Vector((-0.6, 0.4, -1.0)), base)
            k.curl(p, "r", lerp(0.24, 0.45, w), thumb=0.5)
            k.curl(p, "l", 0.24)
            k.look_at(p, Vector((0, -1.0, 1.15)), weight=0.6 * w)
            out.append(p)
        return out

    def clip_talk(self, n):
        k = self.k
        base = self.arm_base()
        out = []
        for f in range(n):
            t = f / n
            p = self.new_pose()
            self.relaxed_arms(p)
            sh = 0.4 * math.sin(2 * math.pi * t)
            self.stand(p, shift=sh, breathe=math.sin(2 * math.pi * 5 * t))
            W, P = k.fk(p)
            g = 0.5 - 0.5 * math.cos(2 * math.pi * t)          # gesture weight, loops
            g2 = 0.5 - 0.5 * math.cos(2 * math.pi * (t * 2 + 0.25))
            tr = Vector((-0.16, -0.26, 1.02 + 0.05 * math.sin(2 * math.pi * 3 * t)))
            k.arm(p, "r", P["hand_r"].lerp(tr, 0.75 * g), Vector((-0.8, 0.3, -1.0)), base)
            tl = Vector((0.18, -0.2, 0.98 + 0.04 * math.sin(2 * math.pi * 2 * t + 1)))
            k.arm(p, "l", P["hand_l"].lerp(tl, 0.45 * g2), Vector((0.8, 0.3, -1.0)), base)
            k.curl(p, "r", 0.18 + 0.1 * g, spread=8 * g)
            k.curl(p, "l", 0.24)
            p["q"]["head"] = p["q"]["head"] @ rq(X, 4 * math.sin(2 * math.pi * 4 * t)) @ rq(Z, 6 * math.sin(2 * math.pi * t + 0.5))
            out.append(p)
        return out

    def clip_look(self, n):
        k = self.k
        out = []
        for f in range(n):
            t = f / n
            p = self.new_pose()
            self.relaxed_arms(p)
            self.stand(p, shift=0.3 * math.sin(2 * math.pi * t + 1.2))
            look = 50 * (env(t, 0.05, 0.22, 0.38, 0.5) - env(t, 0.5, 0.65, 0.82, 0.97))
            for b, w in (("spine_02", 0.12), ("spine_03", 0.18)):
                p["q"][b] = rq(Z, look * w) @ p["q"][b]
            p["q"]["neck_01"] = rq(Z, look * 0.25) @ p["q"]["neck_01"]
            p["q"]["head"] = rq(Z, look * 0.45) @ rq(X, 3 * math.sin(2 * math.pi * 2 * t)) @ p["q"]["head"]
            for s in "lr":
                k.curl(p, s, 0.24)
            out.append(p)
        return out

    def clip_angry(self, n):
        """Hands on hips, head shake, impatient weight shifts."""
        k = self.k
        base = self.arm_base()
        out = []
        for f in range(n):
            t = f / (n - 1)
            w = env(t, 0.0, 0.22, 0.8, 1.0)
            p = self.new_pose()
            self.relaxed_arms(p)
            self.stand(p, shift=0.5 * math.sin(2 * math.pi * 1.5 * t) * w)
            W, P = k.fk(p)
            for s in "lr":
                sign = 1 if s == "l" else -1
                hip = Vector((0.19 * sign, 0.0, 1.0))
                k.arm(p, s, P[f"hand_{s}"].lerp(hip, w), Vector((0.9 * sign, 0.6, -0.2)), base)
                k.curl(p, s, lerp(0.24, 0.55, w), thumb=0.3)
            shake = 9 * math.sin(2 * math.pi * 3 * t) * env(t, 0.25, 0.35, 0.6, 0.75)
            p["q"]["head"] = p["q"]["head"] @ rq(Z, shake) @ rq(X, -3 * w)
            out.append(p)
        return out

    # ------------------------------------------------------------------ clip set
    def build_all(self):
        k = self.k
        sp = self.st["speed"]
        walk_n = round(31 / sp)
        slow_n = round(36 / sp)
        H = k.rest["upperarm_r"]["head"].z
        clips = {
            "idle": (self.clip_idle(120), True),
            "walk": (self.clip_walk(walk_n, 1.3 * walk_n / FPS), True),
            "walk_slow": (self.clip_walk(slow_n, 1.05 * slow_n / FPS), True),
            "reach_mid": (self._reach(54, Vector((-0.14, -0.56, H * 0.78))), False),
            "reach_high": (self._reach(60, Vector((-0.13, -0.5, H + 0.34)), rise=1.0), False),
            "reach_low": (self._reach(72, Vector((-0.14, -0.5, 0.32)), crouch=1.0, bend=0.5), False),
            "give": (self.clip_give(60), False),
            "talk": (self.clip_talk(120), True),
            "look_around": (self.clip_look(120), True),
            "angry": (self.clip_angry(90), False),
        }
        return clips


def _periodic_erode(v, r):
    n = len(v)
    return [min(v[(i + j) % n] for j in range(-r, r + 1)) for i in range(n)]


def _periodic_gauss(v, sigma):
    n = len(v)
    r = int(math.ceil(sigma * 3))
    w = [math.exp(-0.5 * (j / sigma) ** 2) for j in range(-r, r + 1)]
    sw = sum(w)
    return [sum(v[(i + j) % n] * w[j + r] for j in range(-r, r + 1)) / sw for i in range(n)]


# =========================================================================== write
def write_action(skel, name, frames, loop):
    """Keyframes for every frame; bones that never move get two keys."""
    obj = skel.obj
    r = skel.rest
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    if obj.animation_data is None:
        obj.animation_data_create()
    obj.animation_data.action = act
    n = len(frames)
    total = n + 1 if loop else n
    for b in skel.order:
        pb = obj.pose.bones[b]
        pb.rotation_mode = "QUATERNION"
        rqb = r[b]["q"]
        rinv = rqb.inverted()
        vals = []
        prev = None
        for i in range(total):
            q = frames[i % n]["q"].get(b, ID)
            L = rinv @ q @ rqb
            L.normalize()
            if prev is not None and prev.dot(L) < 0:
                L.negate()
            vals.append(L)
            prev = L
        const = all(abs(v.dot(vals[0])) > 0.999999 for v in vals)
        if const and abs(abs(vals[0].w) - 1.0) < 1e-6:
            continue
        idx = [0, total - 1] if const else list(range(total))
        for c in range(4):
            fc = act.fcurve_ensure_for_datablock(obj, f'pose.bones["{b}"].rotation_quaternion', index=c, group_name=b)
            fc.keyframe_points.add(len(idx))
            co = []
            for i in idx:
                co += [float(i), vals[i][c]]
            fc.keyframe_points.foreach_set("co", co)
            for kp in fc.keyframe_points:
                kp.interpolation = "LINEAR"
            fc.update()
    # pelvis translation (local to the pelvis rest frame)
    pinv = r["pelvis"]["q"].inverted()
    locs = [pinv @ frames[i % n]["t"] for i in range(total)]
    for c in range(3):
        fc = act.fcurve_ensure_for_datablock(obj, 'pose.bones["pelvis"].location', index=c, group_name="pelvis")
        fc.keyframe_points.add(total)
        co = []
        for i in range(total):
            co += [float(i), locs[i][c]]
        fc.keyframe_points.foreach_set("co", co)
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
        fc.update()
    act.use_frame_range = True
    act.frame_start = 0
    act.frame_end = total - 1
    return act


def animate(arm_obj, style=None, only=None):
    """Build every clip for this armature; returns {name: action}. The armature
    ends with no active action and every clip pushed to its own NLA track."""
    skel = Skeleton(arm_obj)
    anim = Animator(skel, style)
    acts = {}
    for name, (frames, loop) in anim.build_all().items():
        if only and name not in only:
            continue
        acts[name] = write_action(skel, name, frames, loop)
    ad = arm_obj.animation_data
    ad.action = None
    for name, act in acts.items():
        tr = ad.nla_tracks.new()
        tr.name = name
        st = tr.strips.new(name, 0, act)
        st.name = name
        tr.mute = True
    for pb in arm_obj.pose.bones:
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.location = (0, 0, 0)
    return acts, skel
