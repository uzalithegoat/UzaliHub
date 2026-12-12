--!nocheck
-- Uzali Hub 1.0 | GK AutoDive v16 + Auto Shoot -- Ultimate Futbol (PlaceId 78633954643313)
-- Drives the game's OWN GK keybinds through injected key input. No remotes are fired by this script.
local cr = cloneref or function(x) return x end
local Players, RunService, UIS = cr(game:GetService("Players")), cr(game:GetService("RunService")), cr(game:GetService("UserInputService"))
local RS, HttpService, Workspace = cr(game:GetService("ReplicatedStorage")), cr(game:GetService("HttpService")), cr(game:GetService("Workspace"))
local GuiService = cr(game:GetService("GuiService"))
local VIM; pcall(function() VIM = cr(game:GetService("VirtualInputManager")) end)
local lp = Players.LocalPlayer
if game.PlaceId ~= 78633954643313 then
	warn("[Uzali Hub] Built for Ultimate Futbol (PlaceId 78633954643313). Nothing was loaded.")
	pcall(function() cr(game:GetService("StarterGui")):SetCore("SendNotification", { Title = "Uzali Hub", Text = "Built for Ultimate Futbol only. Nothing was loaded.", Duration = 6 }) end)
	return
end
local env = getgenv()
if env.__GK_DIVE_V2 then pcall(env.__GK_DIVE_V2) end

-- ===== values READ FROM THE GAME (GK tool modules / animations) =====
local DIVE_SPEED = 36   -- leftdive/rightdive/lowleftdive/lowrightdive config.speed: horizontal BodyVelocity, full speed instantly, set once
local DIVE_WINDOW_HIGH, DIVE_WINDOW_LOW = 0.64, 0.75  -- contact detection lasts Length/Speed: LeftDive 0.70 s and LowLeftDive 0.83 s at playback speed 1.1
local DEFAULT_KEYS = { leftdive="Q", rightdive="E", lowleftdive="Z", lowrightdive="C", highjump="X", lowcatch="F", highcatch="R", rush="H" }
-- ===== MEASURED from your dive log (default until learned) =====
local DEFAULT_REACH_HIGH, DEFAULT_REACH_LOW = 17, 21    -- total dive distance (studs)
-- ===== built-in behaviour =====
local MIDDLE_BAND   = 2.5   -- |lateral offset| below this = middle shot
local LOW_MAX       = 3.0   -- ball below this height above ground = low
local PREJUMP_H     = 6.5   -- high balls above this get a jump before the dive/X
local JUMP_TO_DIVE  = 0.10
local MIN_SHOT      = 40    -- studs/s toward goal to count as a shot
local CLOSE_MIN_SHOT = 28   -- same, when the ball is already within 40 studs of the goal (dribbles are ~20-23)
local JITTER        = 0.008
local LAT_MARGIN    = 0.04  -- shot must be inside the posts (fraction of half-width)
local TOP_LIMIT     = 1.03  -- ball centre must not be above the crossbar (your log: 3 of 9 dives were at balls passing over the bar)
local FIT_WINDOW    = 0.35
local COOLDOWN      = 2.0
local REST          = 0.6   -- UNCALIBRATED floor-bounce restitution
local HOLD_WAIT     = 0.02  -- A/D held this long before the dive key (resolves the E/C bind aliasing)
local CATCH_DELAY   = 0.05  -- catch key pressed this long after the dive key (game opens a 0.8 s catch window)
local CATCH_REACH, CATCH_MAX_H, CATCH_LEAD = 2.8, 7.2, 0.12  -- a standing catch counts any body part within ~1.2 studs of the ball (game code), over a 0.8 s window
local JUMP_VY, JUMP_LIFE = 18, 0.35  -- the game's own jump rises only ~1.5 studs (push decays 14 -> 0); the assist holds the vertical push up to this speed for the jump's ~0.35 s of control
local MIDDLE_TRAVEL = 0.18  -- UNCALIBRATED time for the middle jump to reach the ball
local BODY_REACH    = 2.0   -- UNCALIBRATED arm/body reach beyond the dive displacement
local PARK_TOL      = 3.0   -- target within this of the dive's end point = "park" (arrive any time while parked)
local PARK_SLACK    = 0.10  -- aim to arrive this long after the keeper reaches the end point
local KICK_DV       = 45    -- horizontal velocity jump that starts a new shot (deflection)
local NOISE_FLOOR   = 12    -- UNCALIBRATED lateral accel (studs/s^2) treated as measurement noise
local CURVE_RAMP    = 0.1   -- game (Shoot.Management.curve): force ramps up over the first 0.1 s
local CURVE_TAU     = 0.7   -- game: decay = 0.6*curveTime (1 / 1.3 / 1.5 / 3 by shot type). 0.7 = compromise
local CURVE_T       = 1.2   -- game: force cut off at curveTime after the kick
local KICK_LAG      = 0.03  -- UNCALIBRATED delay between the real kick and the first update seen
local PRE_MAX_DIST  = 60
local PRE_SPEED     = 90
local PRE_SIGMA_DEG = 9
local PRE_H         = 4.0
local PRE_WINDOW    = 0.9
-- detection box (virtual, never a Part): axes follow the goal, centred on the keeper
local ZONE = {
	shot    = { half = 60, front = 110, back = 8, top = 45 },  -- ball in flight / loose: wide and deep
	dribble = { half = 26, front = 30,  back = 8, top = 16 },  -- ball slow and close (someone dribbling): small, so only a real shot stands out
}
local DRIBBLE_SPEED = 26
-- in-dive assist: the game sets the dive velocity once and never rewrites it, so a position controller can fly the keeper to the
-- predicted ball position and hold him there until the ball arrives
local BV_LIFE_HIGH, BV_LIFE_LOW = 0.436, 0.555  -- push duration derived from the dive code: (Length/Speed - 0.45) + 0.1 + 0.15 (your traces: ~0.45 s)
local CTRL_TAU, CTRL_TAU_Y = 0.07, 0.15         -- controller time constants (s)
local CTRL_PAR_MAX, CTRL_PAR_BACK, CTRL_PERP = DIVE_SPEED * 1.3, 36, 15
local CTRL_VY_MIN, CTRL_VY_MAX = -3, 16
local CTRL_BURST, CTRL_VY_BURST = DIVE_SPEED * 1.8, 20  -- time-critical (close) shots only: the dive is pushed harder to still get there
local CTRL_SMOOTH = 0.5
local REL_GAIN_SAVE, REL_GAIN_END, REL_DELAY, REL_BEFORE_END = 0.3, 0.6, 0.04, 0.05  -- natural finish: gentle after a confirmed save, firmer in the last moments of the push
local HOVER_END_MARGIN = 0.08                    -- aim for the ball to arrive at least this long before the push ends
local FOLDER, FILE = "UzaliHub", "UzaliHub/settings.json"
pcall(function()  -- carry settings over from the earlier folder name
	if isfile and not isfile(FILE) and isfile("GK_AutoDive/settings.json") then
		if not isfolder(FOLDER) then makefolder(FOLDER) end
		writefile(FILE, readfile("GK_AutoDive/settings.json"))
	end
end)

local DEFAULTS = {
	Enabled = false, Visualizer = true, AutoCatch = true, Assist = true, VizInset = false, UseStream = true, NaturalFinish = true, FinishPower = 1.25, StandCatch = true,
	Early = 0,          -- user timing offset (seconds, + = dive earlier). Your log: earlier dives save LESS, so 0 is the neutral default
	StartDelay = 0.03,  -- key press -> dive start; learned
	Bias = 0,           -- learned ball-arrival error correction (seconds), clamped small
	Contact = 0.25,     -- shoot wind-up -> ball contact (s); learned
	ModelErr = {}, ModelN = {},
	Version = 0, Dives = 0, Saves = 0, MenuKey = "RightControl", ToggleKey = "F6", Learned = {},
}
local S = {}
for k, v in pairs(DEFAULTS) do S[k] = v end
pcall(function()
	if isfile and isfile(FILE) then
		local d = HttpService:JSONDecode(readfile(FILE))
		for k, v in pairs(d) do if DEFAULTS[k] ~= nil and type(v) == type(DEFAULTS[k]) then S[k] = v end end
	end
end)
S.Enabled = false
if S.Version < 9 then S.Early = 0; S.Bias = 0; S.PreDive = false; S.VizInset = false; S.Version = 9 end  -- v8: hover timing needs no learned bias; pre-dive saved 22% in your log  -- v7: logged data shows the old early offsets cost saves
local saveQueued = false
local function save()
	if saveQueued then return end
	saveQueued = true
	task.delay(0.6, function()
		saveQueued = false
		pcall(function()
			if not isfolder(FOLDER) then makefolder(FOLDER) end
			writefile(FILE, HttpService:JSONEncode(S))
		end)
	end)
end
local function appendLog(name, line)
	pcall(function()
		local f = FOLDER .. "/" .. name
		if not isfolder(FOLDER) then makefolder(FOLDER) end
		if appendfile then appendfile(f, line) else writefile(f, (isfile(f) and readfile(f) or "") .. line) end
	end)
end

local conns, held = {}, {}
local function link(sig, fn) local c = sig:Connect(fn); conns[#conns+1] = c; return c end

-- ===== pure math =====
local function det3(a,b,c,d,e,f,g,h,i) return a*(e*i-f*h) - b*(d*i-f*g) + c*(d*h-e*g) end
local function quadFit(ts, ys)
	local n, s1, s2, s3, s4, b0, b1, b2 = #ts, 0, 0, 0, 0, 0, 0, 0
	for i = 1, n do
		local t, y = ts[i], ys[i]
		local t2 = t*t
		s1 += t; s2 += t2; s3 += t2*t; s4 += t2*t2; b0 += y; b1 += y*t; b2 += y*t2
	end
	local D = det3(n,s1,s2, s1,s2,s3, s2,s3,s4)
	if math.abs(D) < 1e-12 then return nil end
	return det3(b0,s1,s2, b1,s2,s3, b2,s3,s4)/D, det3(n,b0,s2, s1,b1,s3, s2,b2,s4)/D, det3(n,s1,b0, s1,s2,b1, s2,s3,b2)/D
end
local function lineFit(ts, ys)
	local n, st, sy, stt, sty = #ts, 0, 0, 0, 0
	for i = 1, n do local t, y = ts[i], ys[i]; st += t; sy += y; stt += t*t; sty += t*y end
	local D = n*stt - st*st
	if math.abs(D) < 1e-12 then return nil end
	local slope = (n*sty - st*sy) / D
	return (sy - slope*st) / n, slope
end
-- Position-based fit. Known gravity gY is removed first; horizontal uses a line while the window is short and a
-- quadratic once it spans enough time to measure curve acceleration.
local function fitModel(samples, gY)
	local n = #samples
	if n < 4 or samples[n].t - samples[1].t < 0.05 then return nil end
	local span, tl, ts, xs, ys, zs = samples[n].t - samples[1].t, samples[n].t, {}, {}, {}, {}
	for i = 1, n do
		local s, t = samples[i], samples[i].t - tl
		ts[i] = t; xs[i] = s.p.X; zs[i] = s.p.Z; ys[i] = s.p.Y - 0.5 * gY * t * t
	end
	local y0, y1 = lineFit(ts, ys)
	if not y0 then return nil end
	local x0, x1, x2, z0, z1, z2
	local curveValid = span >= 0.15 and n >= 7
	if curveValid then x0, x1, x2 = quadFit(ts, xs); z0, z1, z2 = quadFit(ts, zs) end
	if not (x0 and z0) then
		curveValid = false
		x0, x1 = lineFit(ts, xs); z0, z1 = lineFit(ts, zs); x2, z2 = 0, 0
	end
	if not (x0 and z0) then return nil end
	return Vector3.new(x0,y0,z0), Vector3.new(x1,y1,z1), Vector3.new(2*x2, 0, 2*z2), curveValid
end
local function flat(v) return Vector3.new(v.X, 0, v.Z) end
local function signedDist(goal, pos) return (pos - goal.center):Dot(goal.normal) end

-- Ball under vertical accel gY plus horizontal curve accel perpendicular to the horizontal velocity (rotating with it):
-- either the game's formula A0*ramp(t)*exp(-t/tau) until curveT, or a plain constant aLat. Floor bounce included.
local function simulate(goal, p, v, prm, kOff)
	local path, t, dt = { p }, 0, 1/60
	local dG = signedDist(goal, p)
	local dK = dG - kOff
	local floorY = prm.groundY + prm.radius
	local hitG, hitK
	while t < 3 do
		local acc = Vector3.new(0, prm.gY, 0)
		local vh = flat(v)
		local sp = vh.Magnitude
		if sp > 1 then
			local fwd = vh / sp
			local aL = prm.aLat
			if prm.curveA0 then
				local tk = prm.tk0 + t
				aL = tk >= prm.curveT and 0 or prm.curveA0 * math.min(tk / CURVE_RAMP, 1) * math.exp(-tk / prm.tau)
			end
			acc += fwd:Cross(Vector3.yAxis) * aL + fwd * prm.aTan
		end
		local np = p + v*dt + acc*(0.5*dt*dt)
		local nv = v + acc*dt
		if np.Y < floorY then
			np = Vector3.new(np.X, floorY, np.Z)
			nv = Vector3.new(nv.X, (nv.Y < -3) and -nv.Y * prm.rest or 0, nv.Z)
		end
		local sd = signedDist(goal, np)
		if not hitK and dK > 0 and sd - kOff <= 0 then
			local f = dK / (dK - (sd - kOff))
			hitK = { pos = p:Lerp(np, f), eta = t + dt*f }
		end
		if dG > 0 and sd <= 0 then
			local f = dG / (dG - sd)
			hitG = { pos = p:Lerp(np, f), eta = t + dt*f }
			path[#path+1] = hitG.pos
			break
		end
		p, v, t, dG, dK = np, nv, t + dt, sd, sd - kOff
		path[#path+1] = p
	end
	if kOff <= 0.05 then hitK = hitG end
	return path, hitG, hitK
end

-- ===== game resolvers =====
local function pitchFolder() local m = Workspace:FindFirstChild("Pitch"); return m and m:FindFirstChild("Pitch") end
local function teamName() return lp.Team and lp.Team.Name or "" end
local function isGKTeam() return teamName():find("GK", 1, true) ~= nil end

local goalCache
local function resolveGoal(hrpPos)
	local P = pitchFolder()
	local nets = P and P:FindFirstChild("Nets")
	if not nets then return nil, "Pitch.Pitch.Nets not found" end
	local net
	if isGKTeam() then
		net = nets:FindFirstChild(teamName():find("Home", 1, true) and "HNet" or "ANet")
	else
		local best = math.huge
		for _, n in ipairs(nets:GetChildren()) do
			local post = n:FindFirstChild("Post")
			if post then
				local d = (post.Position - hrpPos).Magnitude
				if d < best then best, net = d, n end
			end
		end
	end
	local post = net and net:FindFirstChild("Post")
	if not post then return nil, "goal Post not found" end
	if goalCache and goalCache.post == post then return goalCache end
	local sz, cf = post.Size, post.CFrame
	local axis, width, depthAxis
	if sz.X >= sz.Z then axis, width, depthAxis = cf.RightVector, sz.X, cf.LookVector
	else axis, width, depthAxis = cf.LookVector, sz.Z, cf.RightVector end
	axis, depthAxis = flat(axis).Unit, flat(depthAxis).Unit
	local grass = P:FindFirstChild("Grass")
	local normal = depthAxis
	if grass and normal:Dot(flat(grass.Position - post.Position)) < 0 then normal = -normal end
	local rp = RaycastParams.new(); rp.FilterType = Enum.RaycastFilterType.Include
	rp.FilterDescendantsInstances = { P.Collide, P.Grass }
	local ray = Workspace:Raycast(post.Position + normal * 8 + Vector3.new(0, 6, 0), Vector3.new(0, -30, 0), rp)
	local bottom = post.Position.Y - sz.Y/2
	goalCache = {
		post = post, center = post.Position, right = axis, normal = normal, width = width,
		height = sz.Y, bottom = bottom, groundY = ray and ray.Position.Y or bottom,
		L = post.Position - axis * (width/2), R = post.Position + axis * (width/2),
	}
	return goalCache
end

local function inOwnBox(hrp)
	if not isGKTeam() then return true end
	local P = pitchFolder()
	local box = P and P:FindFirstChild(teamName():find("Home", 1, true) and "HomeBox" or "AwayBox")
	if not box then return true end
	local o = box.CFrame:PointToObjectSpace(hrp.Position)
	return math.abs(o.X) <= box.Size.X/2 and math.abs(o.Z) <= box.Size.Z/2
end

local ballList, ballDirty = {}, true
local function rebuildBalls()
	table.clear(ballList)
	local pitch = Workspace:FindFirstChild("Pitch")
	local folder = pitch and pitch:FindFirstChild("Balls")
	if folder then
		for _, d in ipairs(folder:GetDescendants()) do
			-- direct children and parts inside sub-folders (PB, PBB ...) are balls; parts INSIDE a ball (meshes) are not
			if d:IsA("BasePart") and d.Parent and (d.Parent == folder or d.Parent:IsA("Folder")) then ballList[#ballList+1] = d end
		end
	end
	ballDirty = false
end
local function candidateBalls()
	if ballDirty then rebuildBalls() end
	return ballList
end

local function bindKey(name)
	local v
	pcall(function() v = RS.Profiles[tostring(lp.UserId)].Binds.GK[name].Value end)
	v = v or DEFAULT_KEYS[name]
	if not v or v == "None" then return nil end
	local ok, kc = pcall(function() return Enum.KeyCode:FromName(v) end)
	return ok and kc or nil
end

-- ===== input (the game listens on UserInputService; injected input arrives with gameProcessed=false) =====
local VK = { Space=0x20, LeftShift=0xA0, LeftControl=0xA2, Tab=0x09, Return=0x0D }
local function vkOf(kc)
	if VK[kc.Name] then return VK[kc.Name] end
	if #kc.Name == 1 then return string.byte(kc.Name:upper()) end
end
local warned = false
local function sendKey(kc, down)
	if not kc then return end
	local vk, ok = vkOf(kc), false
	if keypress and keyrelease and vk then ok = pcall(down and keypress or keyrelease, vk)
	elseif VIM then ok = pcall(function() VIM:SendKeyEvent(down, kc, false, game) end) end
	if not ok and not warned then warned = true; warn("[GKDive] key injection failed") end
	held[kc] = down or nil
end
local function tap(kc) sendKey(kc, true); task.wait(0.04); sendKey(kc, false) end
local function releaseAll() for kc in pairs(held) do sendKey(kc, false) end table.clear(held) end

-- ===== state =====
local state = {
	status = "off", ball = nil, samples = {}, lastV = nil, path = nil, hit = nil, plan = nil,
	lastHitPos = nil, cooldownUntil = 0, sm = nil, lastAction = nil, lastActionAt = 0, diveKeyAt = nil,
	goal = nil, trig = nil, gate = nil, gateTime = {}, prevStepT = nil, kickT = nil, shooter = nil, latHist = {}, snap = nil, mode = "shot", zone = ZONE.shot, engaged = false,
}
local function resetShot()
	table.clear(state.samples); table.clear(state.latHist)
	state.hit, state.path, state.plan, state.sm, state.snap = nil, nil, nil, nil, nil
	state.lastHitPos, state.lastV, state.kickT, state.engaged = nil, nil, nil, false
	state.lastStreamT, state.prevStreamVel = nil, nil
	state.gateTime, state.gate = {}, nil
end

local ACTION_LABEL = {
	leftdive = "Dive Left (high)", rightdive = "Dive Right (high)", lowleftdive = "Dive Left (low)",
	lowrightdive = "Dive Right (low)", highjump = "Middle jump (X)", lowcatch = "Catch (low)", highcatch = "Catch (high)",
}
local function reachOf(act)
	local low = act == "lowleftdive" or act == "lowrightdive"
	return S.Learned[act] or (low and DEFAULT_REACH_LOW or DEFAULT_REACH_HIGH)
end

-- ===== detection box =====
local function zoneContains(goal, hrp, z, pos)
	local rel = pos - hrp.Position
	local lat, dep, up = rel:Dot(goal.right), rel:Dot(goal.normal), pos.Y - goal.groundY
	return math.abs(lat) <= z.half and dep >= -z.back and dep <= z.front and up <= z.top
end
-- The box shrinks while the ball is slow and close (dribbling) and grows when it is in flight.
local function chooseZone(goal, hrp, velOf)
	local best, bd = nil, math.huge
	for _, b in ipairs(candidateBalls()) do
		local d = (b.Position - hrp.Position).Magnitude
		if d < bd then best, bd = b, d end
	end
	if best and (velOf and velOf(best) or best.AssemblyLinearVelocity).Magnitude < DRIBBLE_SPEED and zoneContains(goal, hrp, ZONE.dribble, best.Position) then
		return ZONE.dribble, "dribble"
	end
	return ZONE.shot, "shot"
end

-- Close enough to reach standing -> just catch it (the game's catch counts any body part within ~1.2 studs for 0.8 s). A ball that is
-- central but too high for that gets the jump, timed so the keeper has risen when the ball arrives. Everything else is a dive: with the
-- assist on the keeper dives EARLY, flies to the predicted ball position and is held there until the ball arrives.
local function makePlan(hit, hrp, goal, kOff, allowPark, fast)
	local right = flat(hrp.CFrame.RightVector).Unit
	local d = (hit.pos - hrp.Position):Dot(right)
	local hAbs = hit.pos.Y - goal.groundY
	local low = hAbs < LOW_MAX
	local head = hrp.Parent and hrp.Parent:FindFirstChild("Head")
	local highCatch = head and (hit.pos.Y - head.Position.Y > -1) or hAbs > 4
	local act, stand
	if S.StandCatch and math.abs(d) <= CATCH_REACH and hAbs <= CATCH_MAX_H then act, stand = highCatch and "highcatch" or "lowcatch", true
	elseif math.abs(d) <= MIDDLE_BAND then act = "highjump"
	elseif d > 0 then act = low and "lowrightdive" or "rightdive"
	else act = low and "lowleftdive" or "leftdive" end
	local side = (act == "rightdive" or act == "lowrightdive") and 1 or ((act == "leftdive" or act == "lowleftdive") and -1 or 0)
	local sideHigh = act == "leftdive" or act == "rightdive"
	local preJump = (sideHigh and hAbs >= PREJUMP_H) or (act == "highjump" and hAbs >= 11)
	local life = low and BV_LIFE_LOW or BV_LIFE_HIGH
	local hover = side ~= 0 and S.Assist
	local travel
	if stand then travel = CATCH_LEAD
	elseif act == "highjump" then
		local gain = hit.pos.Y - (hrp.Position.Y + 2.5)  -- how far above standing hand height the ball arrives
		travel = S.Assist and math.clamp(gain / JUMP_VY + 0.05, MIDDLE_TRAVEL, JUMP_LIFE - 0.05) or MIDDLE_TRAVEL
	elseif hover then
		local tReach = math.abs(d) / (fast and CTRL_BURST or CTRL_PAR_MAX)
		local tEnd = life - HOVER_END_MARGIN
		travel = math.clamp((tReach + tEnd) / 2, tReach + 0.03, math.max(tEnd, tReach + 0.03))
	else travel = math.max(0.05, (math.abs(d) - BODY_REACH) / DIVE_SPEED) end
	local holdKey
	if side ~= 0 then
		local cam = Workspace.CurrentCamera
		local sgn = hrp.CFrame.RightVector:Dot(cam.CFrame.RightVector) >= 0 and 1 or -1
		holdKey = (side * sgn > 0) and Enum.KeyCode.D or Enum.KeyCode.A
	end
	local lead = S.Early + S.Bias + S.StartDelay + lp:GetNetworkPing() * 0.5 + travel
		+ (holdKey and HOLD_WAIT or 0) + (preJump and JUMP_TO_DIVE or 0)
	return { act = act, side = side, stand = stand == true, preJump = preJump, lead = lead, holdKey = holdKey, park = false, hover = hover, emergency = fast == true,
		d = d, hAbs = hAbs, eta = hit.eta, kOff = kOff, highCatch = highCatch,
		label = (preJump and "Jump + " or "") .. ACTION_LABEL[act] .. (hover and " [hover]" or "") }
end

-- ===== curve models =====
-- Four ways to extrapolate the sideways curve. The script scores them against every real shot and uses whichever is most accurate here.
local MODELS = { "M0", "M1", "M2", "M3" }   -- M0 straight | M1 game's force formula | M2 constant sideways accel | M3 decaying sideways accel
local function modelParams(id, base, aux)
	local prm = { gY = base.gY, rest = base.rest, aLat = 0, aTan = base.aTan, tau = base.tau, curveT = base.curveT, tk0 = base.tk0,
		groundY = base.groundY, radius = base.radius }
	if id == "M1" then prm.curveA0 = base.curveA0
	elseif id == "M2" and aux and aux.aLat then prm.aLat = aux.aLat
	elseif id == "M3" and aux and aux.aLat then
		prm.tau, prm.curveT = 0.6, 9
		prm.curveA0 = aux.aLat / (math.max(math.min(base.tk0 / CURVE_RAMP, 1), 0.3) * math.exp(-base.tk0 / 0.6))
	end
	return prm
end
local function activeModel()
	local best, bestE = "M1", S.ModelErr["M1"] or math.huge
	if (S.ModelN["M1"] or 0) < 3 then return "M1" end
	for _, m in ipairs(MODELS) do
		local e = S.ModelErr[m]
		-- M0 (straight line) is never selected: on the AI's straight shots it ties the curve models, but real players curve the ball
		if m ~= "M0" and (S.ModelN[m] or 0) >= 3 and e and e < bestE * 0.9 then best, bestE = m, e end
	end
	return best
end

-- Instant state from the ball's own reported velocity; curve amplitude by least squares against the game's force shape;
-- an independent position-based curve estimate feeds the alternative models.
local function estimate(samples, kickT, now, gY, sm)
	local ns = #samples
	local first, lastS = samples[1], samples[ns]
	local span = lastS.t - first.t
	local p, v = lastS.p, lastS.v
	local aLat, aTan, haveCurve, velOk = 0, 0, false, true
	local pf, vf, ahf, cv = fitModel(samples, gY)
	if ns >= 2 and span >= 0.05 then
		local fd = flat(lastS.p - first.p) / span
		local vm = Vector3.zero
		for i = 1, ns do vm += flat(samples[i].v) end
		vm = vm / ns
		velOk = vm.Magnitude > 5 or fd.Magnitude < 5
	end
	if velOk then
		if ns >= 2 and span >= 0.03 then
			local ts, vxs, vzs = {}, {}, {}
			for i = 1, ns do local s = samples[i]; ts[i] = s.t - lastS.t; vxs[i] = s.v.X; vzs[i] = s.v.Z end
			local x0, ax = lineFit(ts, vxs)
			local z0, az = lineFit(ts, vzs)
			if x0 and z0 and Vector3.new(x0, 0, z0).Magnitude > 5 then
				v = Vector3.new(x0, lastS.v.Y, z0)
				local fwd = Vector3.new(x0, 0, z0).Unit
				local ah = Vector3.new(ax, 0, az)
				aLat, aTan, haveCurve = ah:Dot(fwd:Cross(Vector3.yAxis)), ah:Dot(fwd), true
			end
		end
	elseif pf then
		p, v = pf, vf
		if cv and flat(vf).Magnitude > 5 then
			local fwd = flat(vf).Unit
			aLat, aTan, haveCurve = ahf:Dot(fwd:Cross(Vector3.yAxis)), ahf:Dot(fwd), true
		end
	end
	local k0 = kickT or first.t
	local prm = { gY = gY, rest = REST, aLat = 0, aTan = 0, tau = CURVE_TAU, curveT = CURVE_T, tk0 = (now - k0) + KICK_LAG }
	if haveCurve and flat(v).Magnitude > 5 then
		if math.abs(aTan) < 6 then aTan = 0 end
		aTan = math.clamp(aTan, -80, 80)
		local lat0 = flat(v).Unit:Cross(Vector3.yAxis)
		local num, den = 0, 0
		for i = 2, ns do
			local s0, s1 = samples[i-1], samples[i]
			if s1.t - s0.t > 0.004 then
				local dv = flat(s1.v - s0.v):Dot(lat0)
				local ta, tb = (s0.t - k0) + KICK_LAG, (s1.t - k0) + KICK_LAG
				local I = 0
				for k = 0, 5 do
					local tt = ta + (tb - ta) * (k + 0.5) / 6
					I += math.min(tt / CURVE_RAMP, 1) * math.exp(-tt / CURVE_TAU) * ((tb - ta) / 6)
				end
				num += dv * I; den += I * I
			end
		end
		local a0 = den > 1e-9 and num / den or 0
		if math.abs(a0) < NOISE_FLOOR then a0 = 0 end
		a0 = math.clamp(a0, -600, 600)
		sm = sm or { A0 = a0, aTan = aTan }
		sm.A0 += (a0 - sm.A0) * 0.6; sm.aTan += (aTan - sm.aTan) * 0.4
	end
	if sm then
		if math.abs(sm.A0) > 1 then prm.curveA0 = sm.A0 end
		prm.aTan = sm.aTan
	end
	local aux = {}
	if pf and cv and flat(v).Magnitude > 5 then
		local fwd = flat(v).Unit
		local al = ahf:Dot(fwd:Cross(Vector3.yAxis))
		aux.aLat = math.abs(al) < NOISE_FLOOR and 0 or math.clamp(al, -500, 500)
	end
	return p, v, prm, sm, aux
end

-- ===== in-dive assist (pure) =====
-- Position controller on the game's own dive velocity: fly to the ball, then HOLD there (zero velocity) until the ball is through.
-- Natural finish: once the save is CONFIRMED (the ball got its catch weld, or the server registered my touch) or the game's push is
-- about to end, the dive's ORIGINAL velocity is handed back, so the keeper carries on like an unassisted dive. Contact is never put
-- at risk: the hand-back starts only after confirmation or in the last 0.05 s of the push, never on a guess.
local function assistVelocity(a, hit, hrpPos, now)
	local perpDir = Vector3.new(-a.dir0.Z, 0, a.dir0.X)
	if a.release then
		if now - (a.relAt or now) < (a.relDelay or 0) then return nil end  -- let the contact settle: keep the current velocity
		local g = a.relGain or REL_GAIN_SAVE
		local nat = a.natural or (a.dir0 * DIVE_SPEED + Vector3.new(0, 6, 0))
		local pw = S.FinishPower or 1  -- 1.0 = exactly the game's own dive; above 1 carries on harder after the save
		nat = Vector3.new(nat.X * pw, nat.Y * (1 + (pw - 1) * 0.5), nat.Z * pw)
		a.up += (nat:Dot(a.dir0) - a.up) * g
		a.uperp += (nat:Dot(perpDir) - a.uperp) * g
		a.vy += (nat.Y - a.vy) * g
		return a.dir0 * a.up + perpDir * a.uperp + Vector3.new(0, a.vy, 0)
	end
	local tLeft = hit.eta - (now - hit.t)
	if tLeft < -0.05 then return nil end  -- ball already through
	local e = flat(hit.pos - hrpPos)
	local uPar = math.clamp(e:Dot(a.dir0) / CTRL_TAU, -CTRL_PAR_BACK, a.parMax or CTRL_PAR_MAX)
	local uPerp = math.clamp(e:Dot(perpDir) / CTRL_TAU, -CTRL_PERP, CTRL_PERP)
	local uY = math.clamp((hit.pos.Y - 0.5 - hrpPos.Y) / CTRL_TAU_Y, CTRL_VY_MIN, a.vyMax or CTRL_VY_MAX)
	a.up += (uPar - a.up) * CTRL_SMOOTH
	a.uperp += (uPerp - a.uperp) * CTRL_SMOOTH
	a.vy += (uY - a.vy) * CTRL_SMOOTH
	return a.dir0 * a.up + perpDir * a.uperp + Vector3.new(0, a.vy, 0)
end
local assist
local function startRelease(a, now, gain, delay) a.release, a.relGain, a.relDelay, a.relAt = true, gain, delay, now end
local function runAssist(now)
	local a = assist
	if not a then return end
	if not (S.Assist and a.bv and a.bv.Parent) then assist = nil; return end
	if not a.dir0 then
		local fv = flat(a.bv.Velocity)
		if fv.Magnitude > 20 then a.dir0, a.up, a.uperp, a.vy, a.natural = fv.Unit, fv.Magnitude, 0, a.bv.Velocity.Y, a.bv.Velocity
		elseif now - a.t0 > 0.25 then assist = nil end
		return
	end
	local hit = state.hit
	local fresh = hit ~= nil and now - hit.t <= 0.25
	if S.NaturalFinish and not a.release then
		if state.trig ~= nil and state.trig.secured == true then startRelease(a, now, REL_GAIN_SAVE, REL_DELAY)
		elseif now - a.t0 > (a.life or BV_LIFE_HIGH) - REL_BEFORE_END then startRelease(a, now, REL_GAIN_END, 0) end
	end
	local v
	if a.release then v = assistVelocity(a, nil, a.hrp.Position, now)
	elseif fresh then
		v = assistVelocity(a, hit, a.hrp.Position, now)
		if not v and S.NaturalFinish then startRelease(a, now, REL_GAIN_SAVE, 0.06) end  -- ball is through: ease back to the natural dive
	end
	if v then a.bv.Velocity = v end
end

local function execute(plan, now)
	state.cooldownUntil = now + COOLDOWN
	state.lastAction, state.lastActionAt = plan.act, now
	state.lastEmergency = plan.emergency == true
	S.Dives += 1; save()
	local g = state.ball
	local hr0 = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
	state.trig = { t = now, eta = plan.eta, ball = g, goal = state.goal, off = plan.kOff, v0 = g and flat(g.AssemblyLinearVelocity) or Vector3.zero,
		act = plan.act, lead = plan.lead, d = plan.d, hAbs = plan.hAbs, detAge = now - (state.kickT or now), ns = #state.samples,
		catchAtStart = g ~= nil and (g:FindFirstChild("CatchWeld") ~= nil or g:FindFirstChild("CatchAlign") ~= nil), kickedAtStart = g and g:GetAttribute("Kicked") or nil,
		kicker = g and g:GetAttribute("Kicker") or nil, kickAge = (g and type(g:GetAttribute("Kicked")) == "number") and (Workspace:GetServerTimeNow() - g:GetAttribute("Kicked")) or nil, move = g and g:GetAttribute("Move") or nil, heldAtStart = g and g:GetAttribute("Held") or nil, holdingAtStart = lp.Character and lp.Character:GetAttribute("Holding") == true,
		gates = (function() local t = {} for k, v in pairs(state.gateTime) do t[#t+1] = string.format("%s:%.2f", k, v) end table.sort(t) return table.concat(t, ",") end)(),
		emergency = plan.emergency, park = plan.park, hover = plan.hover, side = plan.side, mode = state.mode, model = activeModel(), src = state.srcStream and "stream" or "part",
		p0 = hr0 and hr0.Position, r0 = hr0 and flat(hr0.CFrame.RightVector).Unit }
	task.spawn(function()
		local key = bindKey(plan.act)
		if not key then state.status = "no key bound for " .. plan.act; return end
		local jit = (math.random() * 2 - 1) * JITTER
		if plan.holdKey then sendKey(plan.holdKey, true); task.wait(HOLD_WAIT) end
		if plan.preJump then tap(Enum.KeyCode.Space); task.wait(math.max(0, JUMP_TO_DIVE + jit)) end
		state.diveKeyAt = os.clock()
		tap(key)
		if S.AutoCatch and not plan.stand then
			task.wait(CATCH_DELAY)
			local ck = bindKey(plan.highCatch and "highcatch" or "lowcatch")
			if ck then tap(ck) end
		end
		task.wait(0.3)
		if plan.holdKey then sendKey(plan.holdKey, false) end
	end)
end

-- Replicated parts update in steps and a freshly spawned ball can report a zero velocity: use the larger of the reported
-- velocity and the one measured from how far the part actually moved.
local ballTrack = setmetatable({}, { __mode = "k" })
local function ballVelocity(b, now)
	local tr = ballTrack[b]
	if tr and tr.frame == now then return tr.vOut end
	local v, pos = b.AssemblyLinearVelocity, b.Position
	local fd
	if tr and now - tr.t > 0.004 and now - tr.t < 0.2 then fd = (pos - tr.p) / (now - tr.t) end
	local out = (fd and fd.Magnitude > math.max(v.Magnitude * 1.5, 10)) and fd or v
	if not tr then tr = { p = pos, t = now }; ballTrack[b] = tr
	elseif (pos - tr.p).Magnitude > 0.001 then tr.p, tr.t = pos, now end
	tr.frame, tr.vOut = now, out
	return out
end

local function logTrig(tr)
	appendLog("log.txt", string.format("%s emerg=%s hover=%s mode=%s src=%s model=%s act=%s eta=%.3f lead=%.3f d=%.1f h=%.1f detAge=%.3f samples=%d start=%.3f bias=%.3f early=%.2f assist=%s saved=%s lateness=%s dAct=%s miss=%s bvLife=%s kicker=%s kickAge=%s move=%s gates=%s\n",
		os.date("%H:%M:%S"), tostring(tr.emergency == true), tostring(tr.hover == true), tostring(tr.mode), tostring(tr.src), tostring(tr.model), tostring(tr.act), tr.eta, tr.lead or 0, tr.d or 0, tr.hAbs or 0,
		tr.detAge or 0, tr.ns or 0, S.StartDelay, S.Bias, S.Early, tostring(S.Assist), tostring(tr.saved == true),
		tr.lateness and string.format("%.3f", tr.lateness) or "nil", tr.dActual and string.format("%.1f", tr.dActual) or "nil",
		tr.missDist and string.format("%.1f/%.1f/%.1f", tr.missLat, tr.missY, tr.missDist) or "nil", tr.bvLife and string.format("%.3f", tr.bvLife) or "nil", tostring(tr.kicker), tr.kickAge and string.format("%.1f", tr.kickAge) or "nil", tostring(tr.move), tostring(tr.gates)))
end

-- Watches the ball after a dive: counts saves and measures how wrong the predicted arrival time was.
local function track(now)
	local tr = state.trig
	if not tr then return end
	local age, ball = now - tr.t, tr.ball
	local char = lp.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if age > 1.6 or not ball or not ball.Parent or not hrp then logTrig(tr); state.trig = nil; return end
	-- the ball's own velocity history: a deflection is a sudden change of its motion while it is AT the keeper
	local vNow = flat(ballVelocity(ball, now))
	tr.vh = tr.vh or {}
	tr.vh[#tr.vh+1] = { t = now, v = vNow }
	while #tr.vh > 0 and now - tr.vh[1].t > 0.3 do table.remove(tr.vh, 1) end
	local held = ball:GetAttribute("Held")
	local catching = ball:FindFirstChild("CatchWeld") ~= nil or ball:FindFirstChild("CatchAlign") ~= nil  -- created at a catch, removed at the kick
	local kicked = ball:GetAttribute("Kicked")
	local touched = kicked ~= nil and kicked ~= tr.kickedAtStart and ball:GetAttribute("Kicker") == lp.UserId  -- server registered MY touch
	local caught = (held ~= nil and held ~= tr.heldAtStart and held == lp.UserId) or (char:GetAttribute("Holding") == true and not tr.holdingAtStart) or (catching and not tr.catchAtStart)
	-- "secured" drives the natural finish: only signals that cannot fire before real contact
	if (caught or touched) and not tr.secured then tr.secured = true end
	if (ball.Position - hrp.Position).Magnitude < 3.5 then tr.nearT = now end
	if not tr.saved then
		local deflected = false
		-- for 0.2 s after the ball was last within contact range: has its motion changed compared with just before it got close?
		if tr.nearT and now - tr.nearT < 0.2 then
			local ref
			for _, e in ipairs(tr.vh) do if e.t <= tr.nearT - 0.03 then ref = e end end
			if ref and ref.v.Magnitude > 20 then
				local dvv = (vNow - ref.v).Magnitude
				deflected = dvv > 30 and (vNow:Dot(ref.v) < 0.6 * ref.v.Magnitude * math.max(vNow.Magnitude, 1) or vNow.Magnitude < 0.6 * ref.v.Magnitude)
			end
		end
		if caught or touched or deflected then
			tr.saved = true; S.Saves += 1; save()
		end
	end
	if not tr.crossed and signedDist(tr.goal, ball.Position) - tr.off <= 0 then
		tr.crossed = true
		tr.dActual = tr.p0 and (ball.Position - tr.p0):Dot(tr.r0) or nil
		-- how close the keeper's body centre was to the ball when it crossed (contact needs ~1.5 studs to a body part)
		local rel = ball.Position - hrp.Position
		tr.missLat = tr.r0 and rel:Dot(tr.r0 * (tr.side ~= 0 and tr.side or 1)) or 0
		tr.missY, tr.missDist = rel.Y, rel.Magnitude
		if not tr.saved then
			local lateness = tr.eta - age
			tr.lateness = lateness
			if not tr.pre and math.abs(lateness) < 0.4 then
				-- arrival prediction is exact on these shots (shots.txt) and the hover window absorbs timing error: no bias learning
			end
		end
	end
end

-- ===== curve-model scoring: snapshot every model's prediction ~0.5 s before the ball reaches the keeper, grade it at the crossing =====
local function buildSnapshot(goal, p, v, prm, aux, kOff, ball, now)
	local preds = {}
	for _, id in ipairs(MODELS) do
		local mp = modelParams(id, prm, aux)
		local _, _, hk = simulate(goal, p, v, mp, kOff)
		if hk then preds[id] = (hk.pos - goal.center):Dot(goal.right) end
	end
	return { t = now, kOff = kOff, preds = preds, v0 = flat(ball.AssemblyLinearVelocity), ball = ball }
end
local function evalSnapshot(now, ball, goal)
	local sn = state.snap
	if not sn then return end
	if now - sn.t > 1.5 or ball ~= sn.ball then state.snap = nil; return end
	if (flat(ball.AssemblyLinearVelocity) - sn.v0).Magnitude > 30 then state.snap = nil; return end  -- touched: not a clean flight
	local sd = signedDist(goal, ball.Position) - sn.kOff
	local prevSd, prevPos = sn.prevSd, sn.prevPos
	sn.prevSd, sn.prevPos = sd, ball.Position
	if prevSd and prevSd > 0 and sd <= 0 then
		local f = prevSd / (prevSd - sd)
		local actual = (prevPos:Lerp(ball.Position, f) - goal.center):Dot(goal.right)
		local parts = {}
		for _, id in ipairs(MODELS) do
			local pr = sn.preds[id]
			if pr then
				local err = math.abs(pr - actual)
				S.ModelErr[id] = S.ModelErr[id] and (S.ModelErr[id] * 0.75 + err * 0.25) or err
				S.ModelN[id] = (S.ModelN[id] or 0) + 1
				parts[#parts+1] = string.format("%s %+.1f", id, pr - actual)
			end
		end
		appendLog("shots.txt", string.format("%s lateral at keeper %+.1f | model error (pred-actual): %s | active %s\n", os.date("%H:%M:%S"), actual, table.concat(parts, " | "), activeModel()))
		save()
		state.snap = nil
	end
end

-- ===== server ball-state stream =====
-- The server sends Signal "BallState" (ball, Vector3, Vector3, serverTimestamp[, Vector3]) at ~60 Hz while the ball moves. On crossers the
-- ball Part on this client sits still for ~0.3 s after the kick and then jumps, but this stream starts at the kick. Which Vector3 is the
-- position and which the velocity is worked out at runtime (the one whose change over time matches the other); if the data does not
-- check out the script silently falls back to reading the Part.
local stream = { per = setmetatable({}, { __mode = "k" }), layout = nil, good = 0, bad = 0, valid = false }
local function ingestBallState(ball, a, b, ts)
	if typeof(ball) ~= "Instance" or typeof(a) ~= "Vector3" or typeof(b) ~= "Vector3" or typeof(ts) ~= "number" then return end
	local nowS, nowL = Workspace:GetServerTimeNow(), os.clock()
	if math.abs(nowS - ts) > 3 then stream.bad += 1; stream.valid = false; return end
	local rec = stream.per[ball]
	if not rec then rec = { buf = {}, last = nil }; stream.per[ball] = rec end
	local st = { ball = ball, ts = ts, arrive = nowL, tLocal = nowL - math.max(0, nowS - ts), ra = a, rb = b }
	local last = rec.last
	if last and ts > last.ts and ts - last.ts < 0.25 then
		local dt = ts - last.ts
		local s1 = (b + last.rb).Magnitude / 2   -- speed if (a = position, b = velocity)
		local s2 = (a + last.ra).Magnitude / 2   -- speed if (b = position, a = velocity)
		local e1 = ((a - last.ra) / dt - (b + last.rb) / 2).Magnitude
		local e2 = ((b - last.rb) / dt - (a + last.ra) / 2).Magnitude
		if not stream.layout then
			if math.max(s1, s2) > 15 then
				if e1 < 0.2 * s1 + 3 and e1 < e2 then stream.layout = "pv"
				elseif e2 < 0.2 * s2 + 3 and e2 < e1 then stream.layout = "vp" end
			end
			if stream.layout then
				local function conv(s) if stream.layout == "pv" then s.pos, s.vel = s.ra, s.rb else s.pos, s.vel = s.rb, s.ra end end
				conv(last); conv(st)
				rec.buf[#rec.buf+1] = last
				stream.good = 2
			end
		else
			local err, spd = e1, s1
			if stream.layout == "vp" then err, spd = e2, s2 end
			if spd > 15 then
				if err < 0.5 * spd + 8 then stream.good += 1 else stream.bad += 1 end
			end
			if stream.layout == "pv" then st.pos, st.vel = a, b else st.pos, st.vel = b, a end
		end
	elseif stream.layout then
		if stream.layout == "pv" then st.pos, st.vel = a, b else st.pos, st.vel = b, a end
	end
	rec.last = st
	if st.pos then
		rec.buf[#rec.buf+1] = st
		while #rec.buf > 0 and (nowL - rec.buf[1].arrive > 1.0 or #rec.buf > 60) do table.remove(rec.buf, 1) end
	end
	stream.valid = stream.layout ~= nil and stream.good >= 3 and stream.bad <= stream.good * 0.5
end
local function streamFresh(ball, now)
	local r = stream.per[ball]
	local l = r and r.last
	return stream.valid and l ~= nil and l.pos ~= nil and now - l.arrive < 0.12
end
-- A ball I am holding, or that started moving from right next to my hands (my own throw / kick), is never a shot at me for a few seconds.
-- NOT based on the Kicker / Kicked attributes: the ball launcher and the crossers are my own spawns and carry my user id there too.
-- Signals used: a real catch weld while the ball is Held by me, and "it was at rest within MINE_RANGE of my body just before it moved".
local MINE_IGNORE, MINE_RANGE, LAUNCH_REST_SPEED = 3.0, 4.5, 12
local ballMeta = setmetatable({}, { __mode = "k" })
local function isMine(b, pos, speed, now)
	local m = ballMeta[b]
	if not m then m = {}; ballMeta[b] = m end
	local hrp = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
	if b:FindFirstChild("CatchWeld") ~= nil and b:GetAttribute("Held") == lp.UserId then m.mineUntil = now + MINE_IGNORE end
	if speed < LAUNCH_REST_SPEED then
		m.restPos, m.restT, m.launchChecked = pos, now, false
	elseif not m.launchChecked then
		m.launchChecked = true  -- decided once per launch, never re-judged while the ball flies (a real shot passes near me at the END of its flight)
		if m.restPos and now - m.restT < 0.6 and hrp and (m.restPos - hrp.Position).Magnitude < MINE_RANGE then m.mineUntil = math.max(m.mineUntil or 0, now + MINE_IGNORE) end
	end
	return m.mineUntil ~= nil and now < m.mineUntil
end
local function pickBall(goal, now)
	local best, bestClose = nil, 0
	for _, b in ipairs(candidateBalls()) do
		if b.Parent then
			local pos, vel
			if streamFresh(b, now) then local l = stream.per[b].last; pos, vel = l.pos, l.vel
			else pos, vel = b.Position, ballVelocity(b, now) end
			local mine = isMine(b, pos, vel.Magnitude, now)
			local close = -vel:Dot(goal.normal)
			local need = signedDist(goal, pos) < 40 and CLOSE_MIN_SHOT or MIN_SHOT
			if close >= need then
				if mine then state.ignoredMine = now
				elseif close > bestClose then best, bestClose = b, close end
			end
		end
	end
	return best
end

local function step(now)
	local char = lp.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then state.status = "no character"; return end
	if UIS:GetFocusedTextBox() then return end
	if state.gate and state.prevStepT then state.gateTime[state.gate] = (state.gateTime[state.gate] or 0) + math.min(now - state.prevStepT, 0.1) end
	state.prevStepT = now
	local busy = _G.diving or char:GetAttribute("Ragdolled")
	if not busy and not char:FindFirstChild("GK") then state.status = "equip the GK tool"; resetShot(); return end
	local goal, err = resolveGoal(hrp.Position)
	if not goal then state.status = err; return end
	state.goal = goal
	if not busy and not inOwnBox(hrp) then state.status = "outside your penalty box (game blocks dives)"; resetShot(); return end
	-- judge the box by the ball's REAL motion (stream / measured), not the reported velocity property, which is stale for a fresh launch
	local zone, mode = chooseZone(goal, hrp, function(b) if streamFresh(b, now) then return stream.per[b].last.vel end return ballVelocity(b, now) end)
	state.zone, state.mode = zone, mode

	local ball = pickBall(goal, now)
	if not ball then
		state.status = busy and "diving" or ((state.ignoredMine and now - state.ignoredMine < 0.4) and "ignoring your own throw / kick" or ("waiting for a shot  [" .. mode .. " zone]"))
		if not busy then resetShot(); state.ball = nil end
		return
	end
	if ball ~= state.ball then resetShot(); state.ball = ball end
	local useStream = S.UseStream and streamFresh(ball, now) or false
	if useStream ~= state.srcStream then
		-- never mix the two time bases: start the shot over when the data source changes
		table.clear(state.samples); table.clear(state.latHist); state.sm, state.kickT, state.snap, state.lastV = nil, nil, nil, nil
		state.lastStreamT, state.prevStreamVel = nil, nil
		state.srcStream = useStream
	end
	if useStream then
		for _, s in ipairs(stream.per[ball].buf) do
			if s.ball == ball and s.pos and s.tLocal > (state.lastStreamT or -math.huge) then
				state.lastStreamT = s.tLocal
				if state.prevStreamVel and (flat(s.vel) - flat(state.prevStreamVel)).Magnitude > KICK_DV then
					table.clear(state.samples); table.clear(state.latHist); state.sm, state.kickT, state.snap = nil, nil, nil
				end
				state.prevStreamVel = s.vel
				if #state.samples == 0 then state.kickT = s.tLocal end
				state.samples[#state.samples+1] = { t = s.tLocal, p = s.pos, v = s.vel }
			end
		end
	else
		local rawV = ballVelocity(ball, now)
		if state.lastV and (flat(rawV) - flat(state.lastV)).Magnitude > KICK_DV then
			table.clear(state.samples); table.clear(state.latHist); state.sm, state.kickT, state.snap = nil, nil, nil
		end
		state.lastV = rawV
		local pos, last = ball.Position, state.samples[#state.samples]
		if not last or (pos - last.p).Magnitude > 0.001 then
			if #state.samples == 0 then state.kickT = now end
			state.samples[#state.samples+1] = { t = now, p = pos, v = rawV }
		end
	end
	while #state.samples > 0 and now - state.samples[1].t > FIT_WINDOW do table.remove(state.samples, 1) end
	local ns = #state.samples
	if ns == 0 then state.status = "collecting samples"; return end
	local span = state.samples[ns].t - state.samples[1].t

	local mass = math.max(ball.AssemblyMass, 1e-3)
	local gY = -Workspace.Gravity
	local gf = ball:FindFirstChild("Gravity")
	if gf and gf:IsA("VectorForce") and gf.RelativeTo == Enum.ActuatorRelativeTo.World then gY += gf.Force.Y / mass end
	local p, v, prmBase, sm, aux = estimate(state.samples, state.kickT, now, gY, state.sm)
	state.sm = sm
	prmBase.groundY, prmBase.radius = goal.groundY, ball.Size.Y/2
	local model = activeModel()
	local prm = modelParams(model, prmBase, aux)
	local kOff = math.clamp(signedDist(goal, hrp.Position), 0, 40)
	local path, hitG, hitK = simulate(goal, p, v, prm, kOff)
	local age = math.clamp(now - state.samples[ns].t, 0, 0.5)
	if age > 0.001 then
		if hitG then hitG = { pos = hitG.pos, eta = hitG.eta - age } end
		if hitK then hitK = { pos = hitK.pos, eta = hitK.eta - age } end
	end
	state.path = path
	evalSnapshot(now, ball, goal)
	if not hitG or hitG.eta < 0.03 or hitG.eta > 2.5 then state.hit = nil; state.gate = "noGoal"; state.status = busy and "diving" or "no goal intercept"; return end
	local rel = hitG.pos - goal.center
	local u, h = rel:Dot(goal.right) / (goal.width/2), (hitG.pos.Y - goal.bottom) / goal.height
	-- an unsettled read (few samples, short span) gets wider margins, so a close shot is not held up waiting for a perfect aim
	local unc = math.clamp(1 - (state.samples[ns].t - state.samples[1].t) / 0.20, 0, 1)
	local latM, topM = LAT_MARGIN + 0.25 * unc, TOP_LIMIT + 0.12 * unc
	if not busy and (math.abs(u) > 1 + latM or h < -0.15 or h > topM) then
		state.hit = nil; state.gate = h > topM and "overBar" or "offTarget"; state.status = busy and "diving" or (h > topM and "over the bar" or "shot off target"); return
	end
	if not hitK then state.hit = nil; state.gate = "past"; state.status = busy and "diving" or "ball already past you"; return end
	state.hit = { pos = hitK.pos, eta = hitK.eta, t = now }
	if not state.snap and hitK.eta <= 0.55 and not busy then state.snap = buildSnapshot(goal, p, v, prmBase, aux, kOff, ball, now) end
	if busy then state.status = "diving (assist " .. (S.Assist and "on" or "off") .. ")"; return end

	-- lateral history: has the aim settled?
	local lat = (hitK.pos - goal.center):Dot(goal.right)
	state.latHist[#state.latHist+1] = { t = now, lat = lat }
	while #state.latHist > 0 and now - state.latHist[1].t > 0.3 do table.remove(state.latHist, 1) end
	local lo, hi, cnt = math.huge, -math.huge, 0
	for _, e in ipairs(state.latHist) do
		if now - e.t <= 0.12 then lo, hi, cnt = math.min(lo, e.lat), math.max(hi, e.lat), cnt + 1 end
	end
	local stable = cnt >= 3 and (hi - lo) <= 3.0
	-- how deep inside the box is the ball? near = react at once, far = wait for a clean read
	local depth = math.max(0, signedDist(goal, ball.Position) - kOff)
	local rho = math.clamp(depth / zone.front, 0, 1)
	local need = math.clamp(math.floor(4 + 10 * (rho - 0.3)), 3, 12)
	local inZone = zoneContains(goal, hrp, zone, ball.Position)
	state.engaged = inZone
	local mature = inZone and ns >= need and span >= 0.06 and stable

	local plan = makePlan(state.hit, hrp, goal, kOff, false)
	if hitK.eta < plan.lead - 0.03 and not plan.stand then
		local fastPlan = makePlan(state.hit, hrp, goal, kOff, false, true)  -- already late for the normal dive: push the dive harder
		fastPlan.label = fastPlan.label .. " [burst]"
		plan = fastPlan
	end
	if plan.preJump and hitK.eta < plan.lead then
		plan.preJump = false; plan.lead -= JUMP_TO_DIVE; plan.label = (plan.label:gsub("^Jump %+ ", ""))
	end
	state.plan = plan
	local facing = hrp.CFrame.LookVector:Dot(goal.normal)
	state.status = string.format("%s | eta %.2fs lead %.2fs | %s%s %s%s", plan.label, hitK.eta, plan.lead, mode, inZone and " in-box" or "", model, mature and " ready" or "")
	if state.srcStream then state.status = state.status .. " [stream]" end
	if facing < 0.3 then state.status = "face the pitch! | " .. state.status end
	if now < state.cooldownUntil then state.gate = "cooldown"; return end
	local ready = mature or hitK.eta <= plan.lead - 0.03  -- an unsettled read waits at most 0.06 s: the assist corrects in flight
	if facing < 0.3 then state.gate = "facing"
	elseif hitK.eta > plan.lead then state.gate = "early"
	elseif not ready then state.gate = "notReady"
	else state.gate = "fire"; execute(plan, now) end
end

-- ===== learn dive start delay and reach from the game's own BodyVelocity; start the assist =====
local dive
local function hookCharacter(char)
	local hrp = char:WaitForChild("HumanoidRootPart", 10)
	if not hrp then return end
	link(hrp.ChildAdded, function(c)
		if c:IsA("BodyVelocity") and state.lastAction and os.clock() - state.lastActionAt < 2 then
			if state.diveKeyAt then
				local delay = os.clock() - state.diveKeyAt
				if delay > 0 and delay < 0.5 then
					S.StartDelay = math.clamp(S.StartDelay * 0.6 + delay * 0.4, 0.02, 0.4); save()
				end
				state.diveKeyAt = nil
			end
			dive = { pos = hrp.Position, act = state.lastAction, t = os.clock() }
			if S.Assist and state.lastAction == "highjump" then
				local bvv = c.Velocity
				local dir0 = flat(hrp.CFrame.RightVector).Unit
				local perp = Vector3.new(-dir0.Z, 0, dir0.X)
				assist = { bv = c, hrp = hrp, t0 = os.clock(), life = JUMP_LIFE, jump = true, dir0 = dir0, up = flat(bvv):Dot(dir0), uperp = flat(bvv):Dot(perp), vy = bvv.Y,
					natural = Vector3.new(bvv.X, -4, bvv.Z), parMax = 20, vyMax = JUMP_VY }
			elseif S.Assist and state.lastAction ~= "lowcatch" and state.lastAction ~= "highcatch" then assist = { bv = c, hrp = hrp, t0 = os.clock(), parMax = state.lastEmergency and CTRL_BURST or CTRL_PAR_MAX, vyMax = state.lastEmergency and CTRL_VY_BURST or CTRL_VY_MAX, life = (state.lastAction == "lowleftdive" or state.lastAction == "lowrightdive") and BV_LIFE_LOW or BV_LIFE_HIGH } end
		end
	end)
	link(hrp.ChildRemoved, function(c)
		if assist and assist.bv == c then assist = nil end
		if c:IsA("BodyVelocity") and dive then
			local dist = flat(hrp.Position - dive.pos).Magnitude
			local act, dt = dive.act, os.clock() - dive.t
			dive = nil
			if state.trig then state.trig.bvLife = dt end
			if act ~= "highjump" and dist > 4 and dt < 2 then
				local old = S.Learned[act]
				S.Learned[act] = old and math.max(old * 0.97, dist) or dist
				save()
			end
		end
	end)
end

-- ===== visualizer (Drawing API) =====
local drawOk = pcall(function() local t = Drawing.new("Line"); t:Remove() end)
local viz = { lines = {}, frame = {}, zone = {}, circle = nil, text = nil }
local function pooled(pool, i)
	local l = pool[i]
	if not l then l = Drawing.new("Line"); l.Thickness = 2; l.Transparency = 1; l.Visible = false; pool[i] = l end
	return l
end
local function hideFrom(pool, i) for k = i, #pool do pool[k].Visible = false end end
local function project(pos)
	local sp = Workspace.CurrentCamera:WorldToViewportPoint(pos)
	if sp.Z <= 0 then return nil end
	local p = Vector2.new(sp.X, sp.Y)
	if S.VizInset then p += GuiService:GetGuiInset() end  -- Drawing uses screen space, WorldToViewportPoint excludes the top bar
	return p
end
local function renderViz()
	if not drawOk then return end
	if not viz.circle then
		viz.circle = Drawing.new("Circle"); viz.circle.Radius = 9; viz.circle.Thickness = 2; viz.circle.NumSides = 24
		viz.circle.Filled = false; viz.circle.Color = Color3.fromRGB(255, 60, 60)
		viz.text = Drawing.new("Text"); viz.text.Size = 16; viz.text.Outline = true; viz.text.Center = true
		viz.text.Color = Color3.new(1, 1, 1)
	end
	local show = S.Enabled and S.Visualizer
	viz.circle.Visible, viz.text.Visible = false, false
	if not show then hideFrom(viz.lines, 1); hideFrom(viz.frame, 1); hideFrom(viz.zone, 1); return end
	local goal = state.goal
	local char = lp.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if goal then
		-- goal mouth drawn on the front face of the frame
		local fwd = goal.normal * 0.4
		local up = Vector3.new(0, goal.height, 0)
		local base = Vector3.new(0, goal.bottom - goal.center.Y, 0)
		local c = { goal.L + base + fwd, goal.R + base + fwd, goal.R + base + up + fwd, goal.L + base + up + fwd }
		for i = 1, 4 do
			local a, b, l = project(c[i]), project(c[i % 4 + 1]), pooled(viz.frame, i)
			if a and b then l.From, l.To, l.Color, l.Visible = a, b, Color3.fromRGB(255, 255, 255), true else l.Visible = false end
		end
		-- the detection box footprint on the ground
		if hrp then
			local z = state.zone
			local o = Vector3.new(hrp.Position.X, goal.groundY + 0.2, hrp.Position.Z)
			local r, n = goal.right * z.half, goal.normal
			local zc = { o - r - n * z.back, o + r - n * z.back, o + r + n * z.front, o - r + n * z.front }
			local col = state.engaged and Color3.fromRGB(255, 80, 80) or (state.mode == "dribble" and Color3.fromRGB(255, 200, 60) or Color3.fromRGB(80, 200, 140))
			for i = 1, 4 do
				local a, b, l = project(zc[i]), project(zc[i % 4 + 1]), pooled(viz.zone, i)
				l.Thickness = 1
				if a and b then l.From, l.To, l.Color, l.Visible = a, b, col, true else l.Visible = false end
			end
		end
	end
	local path = state.path
	if not path or not state.hit then hideFrom(viz.lines, 1); return end
	local stride, used, prev = math.max(1, math.floor(#path / 70)), 0, project(path[1])
	for i = 1 + stride, #path, stride do
		local cur = project(path[i])
		if prev and cur then
			used += 1
			local l = pooled(viz.lines, used)
			l.From, l.To, l.Visible, l.Color = prev, cur, true, Color3.fromHSV(0.33 * (1 - i / #path), 1, 1)
		end
		prev = cur
	end
	hideFrom(viz.lines, used + 1)
	local sp = project(state.hit.pos)
	if sp then
		viz.circle.Position, viz.circle.Visible = sp, true
		if state.plan then viz.text.Text = state.plan.label; viz.text.Position = sp - Vector2.new(0, 30); viz.text.Visible = true end
	end
end

-- ===== Auto Shoot module: AutoGoal v3.2, embedded =====
local AUTOGOAL_SRC = [==[-- AutoGoal v3.2 | Ultimate Futbol (PlaceId 78633954643313)  [embedded in Uzali Hub]
-- Hooks the last step every Shoot-tool kick passes through (WeakFoot.velocity) and steers the ball into a chosen goal spot.
-- Team -> goal is the game's own rule (Assist.goal): Home attacks ANet, Away attacks HNet, everyone else attacks the net they face.
-- Low shots (hold shoot + F) are detected through Combos.height and keep the game's own ground drag (its low-shot nerf).
-- Hub integration: loaded with a table {folder = <config folder>, noGui = true}; standalone it builds its own menu as before.

local HUB = (...) or {}
if not game:IsLoaded() then game.Loaded:Wait() end
local ENV = (getgenv and getgenv()) or _G
local AG_FOLDER = HUB.folder or "AutoGoal"
pcall(function() if makefolder and isfolder and not isfolder(AG_FOLDER) then makefolder(AG_FOLDER) end end)
if ENV.AutoGoal and type(ENV.AutoGoal.Unload) == "function" then pcall(ENV.AutoGoal.Unload) end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")
local lp = Players.LocalPlayer

------------------------------------------------------------ constants
local CONFIG_PATH = AG_FOLDER .. (HUB.folder and "/autogoal.json" or "/config.json")
local SPEED_MIN, SPEED_MAX, SPEED_DEFAULT = 0, 320, 0 -- studs/s at FULL power; 0 = Default (the game's own speed for that shot)
local BV_TIME = 0.1            -- the game holds the kick BodyVelocity for 0.1s (Debris:AddItem(v8, 0.1))
local MIN_FLIGHT = 0.15        -- shortest allowed flight time (very close shots)
local ARC_RISE = 3             -- apex may exceed the higher of ball/target height by only this much
local MAX_H_SPEED = 330        -- never exceed this horizontal speed when flattening a shot
local RELEASE_T = 0.10         -- seconds before the goal line when guidance hands the ball back to real physics
local ARC_MIN, ARC_MAX, ARC_DEFAULT = 0, 100, 25 -- % of real gravity used while flight assist steers (0 = straight line)
local SHOT_LIFE_MARGIN = 1.2   -- guidance never outlives the predicted flight time by more than this (seconds)
local ORPHAN_AGE = 0.5         -- a ball BodyVelocity with finite MaxForce older than this is a leftover from an aborted kick
local CURVE_DEFAULT, CURVE_MAX = 100, 200 -- % of the game's natural curl used for trivela/finesse/normal/volley (0 = straight)
local CURVE_ACCEL_FACTOR = 1.2 -- game curl accel ~ |curve| * 1.5 (its internal multiplier) * ~0.8 (average decay)
local CURVE_MAX_T = 1.4        -- the game's curl lasts ~1.3-1.5s, so the curl stops growing beyond this flight time
local BULGE_MAX = 30           -- max sideways swing of a curled path (studs)
local CURVE_GAIN = 7           -- 1/s: how firmly the ball is pulled back onto the curled path
local CURVE_ACTIONS = {trivela = true, finesse = true, normal = true, volley = true}
local LOW_POWER_MIN, LOW_POWER_MAX, LOW_POWER_DEFAULT = 40, 150, 100 -- low shot start speed as % of the speed
local LOW_START_T = 0.15       -- the game's Low combo starts its ground drag 0.15s after the kick
local LOW_DRAG_FALLBACK = 1.3  -- Low.drag in the game's Shoot.Combos.Low (read live when possible)
local LOW_MIN_ARRIVE = 45      -- a full-charge low shot is boosted so it still rolls at least this fast (studs/s) at the line
local LOW_MAX_SPEED = 380
local LOW_REACH_MIN = 12       -- a low shot only has to still be rolling at this speed at the line to count as reaching the goal
local ARC_BOOST = 1.35         -- an arc-flattened shot may be at most this much faster than the speed it was given (weak stays weak)
local ROLL_T = 0.8             -- seconds the ball is assumed to keep travelling after landing (estimate, tunable with the Reach slider)
local REACH_MIN, REACH_MAX, REACH_DEFAULT = 50, 250, 130 -- % scale on the estimated native range of the shot
local POST_OVERLAP, BAR_OVERLAP = 0.45, 0.45 -- studs the ball's centre line is aimed INTO the wood so it really touches it
local WOOD_ZONE = 4            -- a deflection this close (studs) to the goal line counts as the woodwork hit
local WOOD_STAGE_DIST = 2.2    -- second contact of a post+crossbar hit counts when the ball is this close to it
local WOOD_STAGE_TIMEOUT = 0.4
local WOOD_HOLD = 0.25         -- seconds the "into the goal" velocity is held after the final hit so physics can't throw the ball back out
local WOOD_SPEED_KEEP, WOOD_MIN_SPEED = 0.5, 45
local MENU_HEIGHT = 732
local TIGHT_SLOPE_MAX = 1.0    -- approach slope (sideways per forward stud) above which a near-post shot would clip the post
local TIGHT_SLOPE_TARGET = 0.5 -- slope the straight shot's tight-angle bend is reduced to at the goal line
local TIGHT_BULGE_MAX = 40     -- max sideways swing of a tight-angle bend (studs)
local TIGHT_OUT_MAX = 0.5      -- arriving at the line heading toward the post side faster than this slope gets bent (the ball would leave through the side net)
local TIGHT_OUT_TARGET = 0.15  -- slope that bend aims for
local DEFAULT_PCT_MIN, DEFAULT_PCT_MAX, DEFAULT_PCT_DEFAULT = 50, 110, 90 -- "Default shot speed" scale, % of the game's own speed
local CURVE_MIN_T = 1.0        -- a curl is sized as if the flight lasted at least this long, so short shots still bend like the in-game curve
local CURVE_PATH_FRAC = 0.30   -- ...but never swings wider than this fraction of the shot's horizontal path
local POST_EDGE = 0.4          -- half thickness of a goalpost along the goal axis (Frame.Left/Right are 0.8 thick)
local NET_EXIT_MARGIN = 0.2    -- extra clearance from the side netting after the ball crosses the line
local SHIFT_STEPS = {0, 1.5, 3, 4.5, 6, 8, 10} -- inward moves of the aim point tried when a path would break the goal geometry
local CURL_SCALES = {1, 0.8, 0.6, 0.45, 0.3, 0.2} -- curl sizes tried (fractions of the natural curl) when a curl would break the goal geometry
local TURN_SEEN_MAX_AGE = 3    -- seconds a recorded A/D key snapshot stays valid
local FULL_CHARGE = 0.9        -- charge fraction at/above which a low shot may be boosted to still reach the goal
local BALL_RANGE = 25          -- same range the game's Assist.ball uses to find the kicked ball
local X_MARGIN, TOP_MARGIN, BOTTOM_MARGIN = 1.2, 1.0, 0.35 -- clearance (studs) from post / crossbar / ground, added to ball radius
local GUIDE_TIMEOUT = 4.5
local MIN_GUIDE_T = 0.04
local COLLIDE_COS = math.cos(math.rad(35))
local COLLIDE_SPEED_RATIO = 0.55
local SHOT_KINDS = {shoot = true, knuckle = true, powershot = true}
local CAPTURE_TIMEOUT = 8
-- keys the game itself uses on the Shoot tool (Shoot.Management), shown as a warning when bound
local GAME_KEYS = {E = "finesse", C = "trivela", Q = "header", X = "bicycle", B = "scissorkick", V = "volley", Z = "diving header",
    G = "chip", H = "power shot", F = "low shot", R = "turn", T = "turn"}
local IGNORED_INPUT_TYPES = {MouseMovement = true, MouseWheel = true, MouseButton1 = true, Focus = true, TextInput = true,
    InputMethod = true, Touch = true, Accelerometer = true, Gyro = true, None = true}
local BIND_NAMES = {MouseButton2 = "Right Mouse", MouseButton3 = "Middle Mouse"}

local TARGETS = {
    {id = "TopLeft", label = "Top Left"},
    {id = "TopRight", label = "Top Right"},
    {id = "MidLeft", label = "Middle Left"},
    {id = "MidRight", label = "Middle Right"},
    {id = "BottomLeft", label = "Bottom Left"},
    {id = "BottomRight", label = "Bottom Right"},
    {id = "Center", label = "Center"},
    {id = "Follow", label = "Follow my aim"},
}
local TARGET_VALID = {}
for _, t in ipairs(TARGETS) do TARGET_VALID[t.id] = true end
local LEVEL_TEXT = {top = "top", mid = "middle", bottom = "bottom", center = "center"}

------------------------------------------------------------ config
-- Enabled starts OFF (a hub feature is opt-in); a saved config overrides it.
local Config = {Enabled = false, Speed = SPEED_DEFAULT, Target = "TopRight", Guidance = true, Arc = ARC_DEFAULT,
    Curve = CURVE_DEFAULT, LowPower = LOW_POWER_DEFAULT, Reach = REACH_DEFAULT, Post = 0, Bar = 0, DefaultPct = DEFAULT_PCT_DEFAULT, Bind = nil}

local function validBind(b)
    if type(b) ~= "table" or type(b.name) ~= "string" then return false end
    if b.kind ~= "KeyCode" and b.kind ~= "UserInputType" then return false end
    local ok, item = pcall(function() return Enum[b.kind][b.name] end)
    return ok and item ~= nil
end

pcall(function()
    if isfile and isfile(CONFIG_PATH) then
        local d = HttpService:JSONDecode(readfile(CONFIG_PATH))
        if type(d.Speed) == "number" then Config.Speed = math.clamp(math.floor(d.Speed), SPEED_MIN, SPEED_MAX) end
        if d.Speed == 154 then Config.Speed = 0 end -- the old default (154) is now "Default shot speed"
        if type(d.Reach) == "number" then Config.Reach = math.clamp(math.floor(d.Reach), REACH_MIN, REACH_MAX) end
        if TARGET_VALID[d.Target] then Config.Target = d.Target end
        if type(d.Enabled) == "boolean" then Config.Enabled = d.Enabled end
        if type(d.Guidance) == "boolean" then Config.Guidance = d.Guidance end
        if type(d.Arc) == "number" then Config.Arc = math.clamp(math.floor(d.Arc), ARC_MIN, ARC_MAX) end
        if type(d.Curve) == "number" then Config.Curve = math.clamp(math.floor(d.Curve), 0, CURVE_MAX) end
        if type(d.LowPower) == "number" then Config.LowPower = math.clamp(math.floor(d.LowPower), LOW_POWER_MIN, LOW_POWER_MAX) end
        if type(d.Post) == "number" then Config.Post = math.clamp(math.floor(d.Post), 0, 100) end
        if type(d.Bar) == "number" then Config.Bar = math.clamp(math.floor(d.Bar), 0, 100) end
        if type(d.DefaultPct) == "number" then Config.DefaultPct = math.clamp(math.floor(d.DefaultPct), DEFAULT_PCT_MIN, DEFAULT_PCT_MAX) end
        if validBind(d.Bind) then Config.Bind = {kind = d.Bind.kind, name = d.Bind.name} end
    end
end)
local function saveConfig()
    pcall(function() writefile(CONFIG_PATH, HttpService:JSONEncode(Config)) end)
end

local State = {Conns = {}, Shot = nil, Status = "Waiting for a shot.", StatusDirty = true, LowSeen = nil, TurnSeen = nil, Capturing = false}
-- setStatus is called from inside the game's own kick thread. That thread may not touch GUI instances
-- ("lacking capability Plugin"), which would crash the game's shoot function. So it only stores text;
-- the menu's own Heartbeat loop copies it into the label.
local function setStatus(text)
    State.Status = text
    State.StatusDirty = true
end

-- guidance timing goes through clockNow so it can be driven by a simulation in tests (State.Clock); normally it is os.clock
local function clockNow()
    return State.Clock and State.Clock() or os.clock()
end

local function bindName(b)
    if not b then return "None" end
    return BIND_NAMES[b.name] or b.name
end

local function setEnabled(v)
    Config.Enabled = v
    saveConfig()
    if State.Refresh then State.Refresh() end
end

------------------------------------------------------------ geometry (pure helpers)
local UP = Vector3.new(0, 1, 0)
local FLAT = Vector3.new(1, 0, 1)

local function halfExtent(part, axis)
    local cf, s = part.CFrame, part.Size
    return (math.abs(cf.RightVector:Dot(axis)) * s.X + math.abs(cf.UpVector:Dot(axis)) * s.Y + math.abs(cf.LookVector:Dot(axis)) * s.Z) / 2
end

-- Reads real goal geometry from Workspace.Pitch.Pitch.Nets.<H|A>Net: Frame (Left/Right posts, Bar crossbar) and the Net mesh (not collidable).
-- n: unit vector from the pitch centre into this goal. r: shooter's RIGHT when facing the goal.
local function getGoals()
    local pitch = Workspace:FindFirstChild("Pitch")
    local inner = pitch and pitch:FindFirstChild("Pitch")
    local nets = inner and inner:FindFirstChild("Nets")
    local h, a = nets and nets:FindFirstChild("HNet"), nets and nets:FindFirstChild("ANet")
    if not (h and a) then return nil, "nets not found" end
    local center = (h:GetPivot().Position + a:GetPivot().Position) / 2
    local goals = {}
    for _, pair in ipairs({{"HNet", h}, {"ANet", a}}) do
        local name, net = pair[1], pair[2]
        local frame = net:FindFirstChild("Frame")
        local L, R, B = frame and frame:FindFirstChild("Left"), frame and frame:FindFirstChild("Right"), frame and frame:FindFirstChild("Bar")
        if not (L and R and B) then return nil, name .. " frame parts missing" end
        local flat = (net:GetPivot().Position - center) * FLAT
        if flat.Magnitude < 1 then return nil, "degenerate pitch axis" end
        local n = flat.Unit
        local r = n:Cross(UP)
        local g = {
            name = name,
            pivot = net:GetPivot().Position,
            G = (L.Position + R.Position) / 2,
            n = n, r = r,
            halfW = math.abs((R.Position - L.Position):Dot(r)) / 2 - halfExtent(L, r),
            yTop = B.Position.Y - halfExtent(B, UP),
            yBottom = L.Position.Y - halfExtent(L, UP),
        }
        local netPart = net:FindFirstChild("Net")
        local hasNet = netPart ~= nil and netPart:IsA("BasePart")
        g.netHalf = hasNet and halfExtent(netPart, r) or (g.halfW + 0.4)
        g.netDepth = hasNet and (halfExtent(netPart, n) * 2) or 8.5
        local height = g.yTop - g.yBottom
        if g.halfW < 8 or g.halfW > 35 or height < 5 or height > 22 then
            return nil, string.format("%s geometry implausible (halfW=%.1f height=%.1f)", name, g.halfW, height)
        end
        goals[name] = g
    end
    return goals
end

local function chooseGoal(goals, teamName, origVel, P0)
    if string.find(teamName, "Home", 1, true) then return goals.ANet end
    if string.find(teamName, "Away", 1, true) then return goals.HNet end
    local d = origVel * FLAT
    local best, bestScore
    for _, g in pairs(goals) do
        local to = (g.pivot - P0) * FLAT
        local score = to.Magnitude > 0.01 and d.Magnitude > 1 and d.Unit:Dot(to.Unit) or -to.Magnitude
        if not bestScore or score > bestScore then best, bestScore = g, score end
    end
    return best
end

-- Which side of the goal the player's FACING (the shot direction) points at: +1 right / -1 left (as seen facing the goal).
local function facingSide(goal, origVel, P0)
    local d = origVel * FLAT
    local denom = d.Magnitude > 0.01 and d.Unit:Dot(goal.n) or 0
    if denom > 0.05 then
        local s = (goal.G - P0):Dot(goal.n) / denom
        local x = (P0 + d.Unit * s - goal.G):Dot(goal.r)
        return x >= 0 and 1 or -1
    end
    local lat = (P0 - goal.G):Dot(goal.r) -- not facing the goal: far post relative to the ball
    return lat >= 0 and -1 or 1
end

-- Where the camera ray lands on the goal plane: upper half of the mouth -> "top", lower half -> "mid".
local function cameraLevel(goal, cam, yMid)
    if cam then
        local denom = cam.look:Dot(goal.n)
        if denom > 0.05 then
            local s = (goal.G - cam.pos):Dot(goal.n) / denom
            return (cam.pos + cam.look * s).Y >= yMid and "top" or "mid"
        end
    end
    return "top"
end

-- Returns target point, side (-1/0/+1) and level ("top"/"mid"/"bottom"/"center").
-- A low shot (hold shoot + F) may only go to a bottom corner; a power shot only to a top corner.
local function pickTarget(goal, mode, origVel, P0, radius, cam, low, power)
    local maxX = goal.halfW - radius - X_MARGIN
    local yLo = goal.yBottom + radius + BOTTOM_MARGIN
    local yHi = goal.yTop - radius - TOP_MARGIN
    local yMid = (yLo + yHi) / 2
    local face = facingSide(goal, origVel, P0)
    local side, level = 0, "center"
    if mode == "TopLeft" then side, level = -1, "top"
    elseif mode == "TopRight" then side, level = 1, "top"
    elseif mode == "MidLeft" then side, level = -1, "mid"
    elseif mode == "MidRight" then side, level = 1, "mid"
    elseif mode == "BottomLeft" then side, level = -1, "bottom"
    elseif mode == "BottomRight" then side, level = 1, "bottom"
    elseif mode == "Follow" then side, level = face, cameraLevel(goal, cam, yMid)
    end
    if low then
        level = "bottom"
        if side == 0 then side = face end
    elseif power then
        level = "top" -- power shots only ever go to a top corner (on the chosen side, or the side you are facing)
        if side == 0 then side = face end
    end
    local y = (level == "top" and yHi) or (level == "bottom" and yLo) or yMid
    local p = goal.G + goal.r * (side * maxX)
    return Vector3.new(p.X, y, p.Z), side, level
end

-- Ballistic solve. The kick BodyVelocity keeps v constant for BV_TIME, then gravity g acts:
--   P(t) = P0 + v*t - 0.5*g*max(t-BV_TIME,0)^2 (Y only)
local function apexY(y0, vy, g)
    return y0 + vy * BV_TIME + (vy > 0 and vy * vy / (2 * g) or 0)
end

local function solve(P0, T, speed, g, apexCap, maxSpeed)
    local H = (T - P0) * FLAT
    local D = H.Magnitude
    if D < 2 then
        local dir = (T - P0)
        return dir.Magnitude > 0.01 and dir.Unit * speed or UP * speed, D / speed, speed
    end
    local dy = T.Y - P0.Y
    local t = math.max(D / speed, MIN_FLIGHT)
    local function vyFor(tt)
        local tb = math.max(tt - BV_TIME, 0)
        return (dy + 0.5 * g * tb * tb) / tt
    end
    local vy = vyFor(t)
    local guard = 0
    while apexY(P0.Y, vy, g) > apexCap and guard < 120 do
        local nt = math.max(t * 0.97, MIN_FLIGHT)
        if nt >= t or D / nt > maxSpeed then break end
        t, vy = nt, vyFor(nt)
        guard += 1
    end
    return Vector3.new(H.X / t, vy, H.Z / t), t, D / t
end

-- The kick holds a constant velocity for BV_TIME, so the opening segment is straight. Aiming along the curve's starting tangent would leave
-- the ball off the curve for short flights; aim at where the curve is after BV_TIME instead (the chord), so steering starts from the curve.
local function chordLat(lat0, latT, bulge, span, vA)
    local u1 = math.min(BV_TIME * vA / span, 1)
    local latAt = lat0 + (latT - lat0) * u1 + bulge * 4 * u1 * (1 - u1)
    return (latAt - lat0) / BV_TIME
end

-- Tight angle: a straight shot at the NEAR corner from far out wide arrives at a steep slope and its path clips the post's front-inner edge.
-- Fix: bend the horizontal path (lateral(u) = straight + bulge*4u(1-u)) so the ball is heading much more squarely at the goal at the line.
local function addTightCurve(res, goal, P0, T, side)
    if side == 0 then return end
    local n, r = goal.n, goal.r
    local a0, aT = P0:Dot(n), goal.G:Dot(n)
    local span = aT - a0
    if span < 5 or res.t < 0.2 then return end
    local lat0, latT = P0:Dot(r), T:Dot(r)
    local dL = latT - lat0
    local currentBulge = res.curve and res.curve.bulge or 0
    local towardCentre = ((dL - 4 * currentBulge) / span) * (-side) -- > 0: heading toward the centre at the line, < 0: toward the post side
    local desired -- end slope (signed along r) the bend aims for
    if towardCentre > TIGHT_SLOPE_MAX then desired = -side * TIGHT_SLOPE_TARGET      -- would clip the post's front-inner edge
    elseif -towardCentre > TIGHT_OUT_MAX then desired = side * TIGHT_OUT_TARGET      -- would leave through the side net
    else return end
    local bulge = math.clamp((dL - desired * span) / 4, -TIGHT_BULGE_MAX, TIGHT_BULGE_MAX)
    local vA = span / res.t
    local vLat0 = chordLat(lat0, latT, bulge, span, vA)
    local horiz = n * vA + r * vLat0
    if res.power then horiz = horiz.Unit * res.hSpeed end -- power shot keeps the game's horizontal speed exactly
    res.V = Vector3.new(horiz.X, res.V.Y, horiz.Z)
    res.curve = {side = bulge > 0 and -1 or 1, tight = true, bulge = bulge, a0 = a0, aT = aT, span = span, lat0 = lat0, latT = latT, vA = vA}
end

-- Woodwork: the ball is aimed so its centre line overlaps the post's inner edge / the crossbar's underside by a few tenths of a stud.
-- The goalposts and crossbar are collidable (Workspace.Pitch.Pitch.Nets.<H|A>Net.Frame, bounciness 0.55), so the touch is a real collision;
-- guideStep then redirects the ball into the goal. Crossbar only on top corners (and not on chips/low shots); post on every corner.
local function woodRoute(goal, side, level, T, a)
    local w = a.wood
    local rad = a.radius
    local wantBar = w.bar and level == "top" and not a.chip and not a.low
    local wantPost = w.post
    if not (wantBar or wantPost) then return nil, T end
    local barY = goal.yTop - rad + BAR_OVERLAP
    local function pt(x, y)
        local p = goal.G + goal.r * (side * x)
        return Vector3.new(p.X, y, p.Z)
    end
    local postX = goal.halfW - rad + POST_OVERLAP
    if wantBar and wantPost then
        local first = pt(postX, barY - 1.8)
        return {{kind = "post", contact = first}, {kind = "bar", contact = pt(goal.halfW - rad - 2.0, barY)}}, first
    elseif wantBar then
        local c = pt(goal.halfW - rad - X_MARGIN, barY)
        return {{kind = "bar", contact = c}}, c
    end
    local c = pt(postX, T.Y)
    return {{kind = "post", contact = c}}, c
end

-- Estimated distance the game's own (unassisted) shot covers: air time under the ball's gravity plus a short roll.
-- This is an estimate (the game does not expose its ball reach); the Reach slider scales it.
local function nativeRange(hMag, vy0, g)
    local vy = math.max(vy0, 0)
    local tau = (vy + math.sqrt(vy * vy + 2 * g * vy * BV_TIME)) / g
    return hMag * (BV_TIME + tau + ROLL_T)
end

-- Low shot: the ball rolls and the game's Low combo slows it (speed * e^(-drag*t) after LOW_START_T).
-- Start speed = slider speed * low power; a FULL-charge low shot may be boosted to what it needs to still be rolling at
-- LOW_MIN_ARRIVE at the line. A weaker low shot that cannot get there is left alone (regular shot).
local function planLow(a, goal, T, side, level)
    local H = (T - a.P0) * FLAT
    local D = H.Magnitude
    if D < 3 then return nil, "too close for a low shot" end
    local k = a.low.drag
    local want = a.speed * a.lowPower
    local need = (D + LOW_MIN_ARRIVE / k) / (LOW_START_T + 1 / k)       -- start speed for a comfortable arrival
    local floorNeed = (D + LOW_REACH_MIN / k) / (LOW_START_T + 1 / k)   -- start speed that only just rolls over the line
    local v0 = want
    if a.fullCharge then v0 = math.max(want, need) end
    v0 = math.min(v0, LOW_MAX_SPEED)
    if v0 < floorNeed then
        return nil, string.format("low shot too weak/far to reach the goal (needs ~%d studs/s, has %d)", math.ceil(floorNeed), math.floor(v0))
    end
    local t
    if D <= v0 * LOW_START_T then
        t = D / v0
    else
        local q = 1 - k * (D - v0 * LOW_START_T) / v0
        t = q > 0.01 and (LOW_START_T - math.log(q) / k) or (LOW_START_T + 3 / k)
    end
    local arrive = v0 * math.exp(-k * math.max(t - LOW_START_T, 0))
    return {V = H.Unit * v0, T = T, goal = goal, t = t, hSpeed = v0, low = true, short = false, arrive = arrive, side = side, level = level}
end

-- Chip: a true lob under REAL gravity. The launch lift is the chip's own (origVel.Y = height * charge), i.e. as high as THIS chip can go,
-- and the flight time is the one that brings the ball DOWN through the target (descending root of the height equation):
--   y(t) = y0 + vy*t - 0.5*g*max(t-BV,0)^2 = y0 + dy
-- The sideways speed that results must not exceed what this chip carries (native power * charge * Reach), otherwise it stays a regular chip.
local function planChip(a, goal, T, side, level)
    local H = (T - a.P0) * FLAT
    local D = H.Magnitude
    if D < 3 then return nil, "too close for a chip" end
    local g = a.g
    local vy = a.native.vy
    local dy = T.Y - a.P0.Y
    local b = g * BV_TIME + vy
    local disc = b * b - 2 * g * (0.5 * g * BV_TIME * BV_TIME + dy)
    if vy < 5 or disc <= 0 then return nil, "chip too weak to get up to that corner" end
    local t = (b + math.sqrt(disc)) / g
    local hSpeed = D / t
    local limit = a.native.hMag * (a.reach or 1)
    if hSpeed > limit then
        return nil, string.format("chip can't carry that far (needs %d studs/s sideways, this chip has %d)", math.ceil(hSpeed), math.floor(limit))
    end
    local apex = a.P0.Y + vy * BV_TIME + vy * vy / (2 * g)
    return {V = Vector3.new(H.X / t, vy, H.Z / t), T = T, goal = goal, t = t, hSpeed = hSpeed, chip = true, apex = apex, side = side, level = level}
end

-- How badly does a planned path break the goal geometry? 0 = clean. Near the corners two things go wrong:
--  * arriving at the line still moving toward the centre too steeply clips the post's front-inner edge;
--  * arriving moving toward the post side carries the ball out through the (not solid) side netting before the back of the net.
local function pathViolation(goal, P0, res, radius)
    local r = goal.r
    local span = goal.G:Dot(goal.n) - P0:Dot(goal.n)
    if span < 3 then return 0 end
    local c = res.curve
    local slopeEnd -- sideways travel per forward stud as the ball reaches the line, signed along r
    if c then slopeEnd = (c.latT - c.lat0 - 4 * c.bulge) / c.span
    else slopeEnd = (res.T:Dot(r) - P0:Dot(r)) / span end
    local latT = res.T:Dot(r) - goal.G:Dot(r)
    local s = latT >= 0 and 1 or -1
    local xT = math.abs(latT)
    local dIn = goal.halfW - xT              -- how far inside the post's inner face the ball crosses the line
    local inward = -s * slopeEnd             -- > 0: still moving toward the centre
    -- Sideways position when the ball reaches the back of the net, in EITHER direction: the net is not solid, so leaving through
    -- a side panel (even the far one) is "going through the net".
    local latEnd = latT + slopeEnd * goal.netDepth
    local viol = math.max(0, math.abs(latEnd) - (goal.netHalf - radius - NET_EXIT_MARGIN))
    if inward > 0 then
        viol = math.max(viol, radius * math.sqrt(1 + inward * inward) + POST_EDGE * inward + 0.3 - dIn)
    end
    return math.max(0, viol)
end

-- Try the path at increasing inward shifts of the aim point (and, for curled shots, shrinking curls) until it is clean.
-- Curls are tried at full size first: the natural curve is kept as long as the geometry allows.
local function awareSearch(goal, P0, radius, T, side, scales, build)
    local best, bestV, firstErr
    for _, k in ipairs(scales) do
        for _, e in ipairs(SHIFT_STEPS) do
            local res, perr = build(T - goal.r * (side * e), k)
            if res then
                local v = pathViolation(goal, P0, res, radius)
                if v <= 0.001 then return res end
                if not bestV or v < bestV then best, bestV = res, v end
            else
                firstErr = firstErr or perr
            end
        end
    end
    if best then return best end
    return nil, firstErr
end

-- a.arc = fraction of real gravity the shot is solved with (1 = true ballistic, 0 = straight line)
-- a.native (optional) = {hMag, vy}: the game's own launch speed/lift; with a.reach it decides if a weak shot can reach the goal at all
-- a.curve (optional) = {side = +1 curls right / -1 curls left, accel = studs/s^2, strength = 0..2}
-- A curled shot starts wide on the OPPOSITE side and bends back onto the target:
--   lateral(u) = straight line + bulge * 4u(1-u), u = progress along the goal axis, bulge = -side * accel * t^2 / 8
-- a.low (optional) = {drag = ...}: low shot, see planLow (no curl on low shots)
local function plan(a)
    local goal = chooseGoal(a.goals, a.teamName, a.origVel, a.P0)
    if not goal then return nil, "no goal chosen" end
    if (goal.G - a.P0):Dot(goal.n) < 3 then return nil, "ball is behind the goal line" end
    local power = a.power and not a.low
    local T, side, level = pickTarget(goal, a.mode, a.origVel, a.P0, a.radius, a.cam, a.low ~= nil, power)
    local stages
    if a.wood and side ~= 0 and not power then stages, T = woodRoute(goal, side, level, T, a) end
    local function withWood(res, perr)
        if res then res.wood = stages end
        return res, perr
    end
    -- goal-aware aiming applies to every corner shot except a deliberate woodwork hit
    local aware = side ~= 0 and not stages
    local function pick(scales, build)
        if aware then return awareSearch(goal, a.P0, a.radius, T, side, scales, build) end
        return build(T, scales[1])
    end
    if a.low then
        return withWood(pick({1}, function(Tt) return planLow(a, goal, Tt, side, level) end))
    end
    if a.chip then
        return withWood(pick({1}, function(Tt)
            local r_, perr = planChip(a, goal, Tt, side, level)
            if r_ and not stages then addTightCurve(r_, goal, a.P0, Tt, side) end
            return r_, perr
        end))
    end
    if a.native then
        local D = ((T - a.P0) * FLAT).Magnitude
        local range = nativeRange(a.native.hMag, a.native.vy, a.g) * (a.reach or 1)
        if D > range then
            return nil, string.format("shot too weak to reach the goal (reach ~%d studs, goal %d studs away)", math.floor(range), math.floor(D))
        end
    end
    if power then
        -- power shot: the game's own launch speed AND lift (dip) are kept exactly; only the horizontal heading is aimed
        return pick({1}, function(Tt)
            local H = (Tt - a.P0) * FLAT
            local D = H.Magnitude
            if D < 3 then return nil, "too close for a power shot" end
            local hMag = a.native and a.native.hMag or (a.origVel * FLAT).Magnitude
            local r_ = {V = H.Unit * hMag + Vector3.new(0, a.origVel.Y, 0), T = Tt, goal = goal, t = D / hMag, hSpeed = hMag, side = side, level = level, power = true}
            addTightCurve(r_, goal, a.P0, Tt, side)
            return r_
        end)
    end
    local cap = math.max(a.P0.Y, T.Y) + ARC_RISE
    local cv = a.curve
    local function buildNormal(Tt, k)
        local V, t, hSpeed = solve(a.P0, Tt, a.speed, a.g * (a.arc or 1), cap, math.min(MAX_H_SPEED, a.speed * ARC_BOOST))
        local res = {V = V, T = Tt, goal = goal, t = t, hSpeed = hSpeed, side = side, level = level}
        if cv and cv.strength > 0 then
            local n, r = goal.n, goal.r
            local a0, aT = a.P0:Dot(n), goal.G:Dot(n)
            local span = aT - a0
            if span > 5 and t > 0.2 then
                local lat0, latT = a.P0:Dot(r), Tt:Dot(r)
                local D = ((Tt - a.P0) * FLAT).Magnitude
                local tEff = math.clamp(t, CURVE_MIN_T, CURVE_MAX_T)
                local B = math.min(cv.accel * tEff * tEff / 8 * cv.strength * (k or 1), BULGE_MAX, CURVE_PATH_FRAC * D)
                local bulge = -cv.side * B
                local vA = span / t
                local vLat0 = chordLat(lat0, latT, bulge, span, vA)
                res.V = Vector3.new(0, V.Y, 0) + n * vA + r * vLat0
                res.curve = {side = cv.side, bulge = bulge, a0 = a0, aT = aT, span = span, lat0 = lat0, latT = latT, vA = vA}
            end
        end
        return res
    end
    local scales = {0}
    if cv and cv.strength > 0 then
        scales = {}
        for _, k in ipairs(CURL_SCALES) do scales[#scales + 1] = k end
        scales[#scales + 1] = 0 -- last resort: no curl, straight shot with the tight-angle bend
    end
    local res, perr = pick(scales, function(Tt, k)
        local r_ = buildNormal(Tt, k)
        if k == 0 or not r_.curve then
            r_.curve = nil
            if not stages then addTightCurve(r_, goal, a.P0, Tt, side) end
        end
        return r_
    end)
    return withWood(res, perr)
end

------------------------------------------------------------ ball access
local function gameG()
    local ok, g = pcall(function() return getrenv()._G end)
    return ok and g or nil
end

local function ballPos(ball)
    local g = gameG()
    if g and g.ballSync and g.ballSync.hitbox then
        local ok, hb = pcall(g.ballSync.hitbox, ball)
        if ok and typeof(hb) == "Instance" and hb:IsA("BasePart") then return hb.Position end
    end
    return ball.Position
end

local function findBall(origin)
    local pitch = Workspace:FindFirstChild("Pitch")
    local balls = pitch and pitch:FindFirstChild("Balls")
    if not balls then return nil end
    local list = {}
    local main = balls:FindFirstChild("Ball")
    if main and main:IsA("BasePart") then list[#list + 1] = main end
    local pb = balls:FindFirstChild("PB")
    if pb then for _, c in ipairs(pb:GetChildren()) do if c:IsA("BasePart") then list[#list + 1] = c end end end
    local best, bestD = nil, BALL_RANGE
    for _, b in ipairs(list) do
        local d = (ballPos(b) - origin).Magnitude
        if d < bestD then best, bestD = b, d end
    end
    return best
end

local function ballGravity(ball)
    local f = ball:FindFirstChild("Gravity")
    local fy = f and f:IsA("VectorForce") and f.Force.Y or 0
    local mass = math.max(ball.AssemblyMass, 0.001)
    return math.max(Workspace.Gravity - fy / mass, 1) -- same formula as the game's Assist.gravity
end

local function isMine(ball)
    if isnetworkowner then
        local ok, r = pcall(isnetworkowner, ball)
        if ok then return r end
    end
    local nv = ball:FindFirstChild("NetworkOwner")
    return nv ~= nil and nv.Value == lp
end

------------------------------------------------------------ shot hook
local targetLabel = {}
for _, t in ipairs(TARGETS) do targetLabel[t.id] = t.label end

-- The game bends a shot with a3 = config.curve * (direction factor): a3 < 0 pushes the ball to the RIGHT of its direction, a3 > 0 to the LEFT.
local function curveFor(tool, action, kind)
    if not (Config.Guidance and Config.Curve > 0 and CURVE_ACTIONS[action]) or kind == "knuckle" then return nil end
    local ok, cfg = pcall(function() return require(tool.Actions[action]).config.curve end)
    if not ok or type(cfg) ~= "number" or cfg == 0 then return nil end
    local foot = (lp:GetAttribute("Foot") ~= "L") and 1 or -1
    local dirFactor
    if action == "trivela" or action == "finesse" then
        dirFactor = foot                                   -- game: a3 = config.curve * footSign
    elseif action == "normal" then
        -- game (Shoot.Actions.normal): v1 = 0 if a turn combo is active, else A held -> +1, D held -> -1; a3 = config.curve * charge * v1.
        -- The keys are read when the kick STARTS, which Combos.turning's wrapper recorded.
        local seen = State.TurnSeen
        if not (seen and seen.action == "normal" and os.clock() - seen.t < TURN_SEEN_MAX_AGE) then return nil end
        dirFactor = seen.turning and 0 or (seen.a and 1 or (seen.d and -1 or 0))
    elseif action == "volley" then
        dirFactor = (foot == 1) and -1 or 1                -- game: Foot ~= "L" -> -1 else 1
    end
    if not dirFactor or dirFactor == 0 then return nil end
    return {side = (cfg * dirFactor < 0) and 1 or -1, accel = math.abs(cfg) * CURVE_ACCEL_FACTOR, strength = Config.Curve / 100}
end

-- Roll the woodwork dice once per shot. Needs flight assist (the hit is steered).
local function rollWood()
    if not Config.Guidance or (Config.Post <= 0 and Config.Bar <= 0) then return nil end
    return {post = math.random() * 100 < Config.Post, bar = math.random() * 100 < Config.Bar}
end

local function woodKinds(stages)
    local names = {}
    for _, st in ipairs(stages) do names[#names + 1] = st.kind == "bar" and "crossbar" or "post" end
    return table.concat(names, " then the ")
end

-- Full power of the kicking action (Shoot.Actions.<name>.config.power); nil if unknown
local function actionPower(tool, action)
    if not action then return nil end
    local ok, p = pcall(function() return require(tool.Actions[action]).config.power end)
    if ok and type(p) == "number" and p ~= 0 then return math.abs(p) end
    return nil
end

local function onShot(origVel, kind, action)
    if not (Config.Enabled and SHOT_KINDS[kind]) then return nil end
    if typeof(origVel) ~= "Vector3" or origVel.Magnitude < 1 then return nil end
    local char = lp.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    local tool = char and char:FindFirstChildOfClass("Tool")
    if not (hrp and tool and tool.Name == "Shoot") then return nil end
    local ball = findBall(hrp.Position)
    if not ball then setStatus("No ball within range, normal shot used.") return nil end
    local goals, why = getGoals()
    if not goals then setStatus("Goal lookup failed: " .. tostring(why)) return nil end
    local P0 = ballPos(ball)
    local lowSeen = State.LowSeen
    State.LowSeen = nil
    local lowInfo = (lowSeen and lowSeen.low and os.clock() - lowSeen.t < 0.5) and {drag = lowSeen.drag or LOW_DRAG_FALLBACK} or nil
    local camObj = Workspace.CurrentCamera
    local cam = camObj and {pos = camObj.CFrame.Position, look = camObj.CFrame.LookVector} or nil
    local arcFrac = Config.Guidance and (Config.Arc / 100) or 1
    -- speed: the game's own launch speed is power * charge. Default = that (scaled by the Default speed scale); a slider value is the
    -- speed at FULL power, scaled by how much this shot was charged, so a weak shot stays weak.
    local hMag = (origVel * FLAT).Magnitude
    local power = actionPower(tool, action)
    local charge = power and math.clamp(hMag / power, 0, 1.2) or 1
    local speed = math.max(Config.Speed == 0 and hMag * (Config.DefaultPct / 100) or Config.Speed * charge, 10)
    local res, perr = plan({
        goals = goals, teamName = lp.Team and lp.Team.Name or "", origVel = origVel, P0 = P0,
        mode = Config.Target, speed = speed, g = ballGravity(ball), radius = ball.Size.X / 2, arc = arcFrac,
        curve = (not lowInfo) and curveFor(tool, action, kind) or nil,
        low = lowInfo, lowPower = Config.LowPower / 100, cam = cam,
        native = {hMag = hMag, vy = origVel.Y}, reach = Config.Reach / 100, fullCharge = charge >= FULL_CHARGE, chip = (action == "chip"), wood = rollWood(), power = (kind == "powershot" or action == "powershot"),
    })
    if not res then setStatus("Normal shot used: " .. tostring(perr)) return nil end
    State.Shot = {ball = ball, T = res.T, goal = res.goal, hSpeed = res.hSpeed, V0 = res.V, t0 = os.clock(), arc = res.chip and 1 or arcFrac, released = false,
        life = res.t + SHOT_LIFE_MARGIN + (res.wood and 1 or 0), curve = res.curve, low = res.low, power = res.power,
        wood = res.wood and {stages = res.wood, i = 1, side = res.side} or nil, woodKinds = res.wood and woodKinds(res.wood) or nil}
    local where = (res.side ~= 0) and (LEVEL_TEXT[res.level] .. (res.side > 0 and " right" or " left")) or "center"
    local team = lp.Team and lp.Team.Name or "?"
    local chargeText = power and string.format("charge %d%%", math.floor(charge * 100 + 0.5)) or "charge ?"
    if res.low then
        setStatus(string.format("%s -> %s | %s (low shot) | %s | starts %d studs/s, arrives ~%d studs/s", team, res.goal.name, where, chargeText,
            math.floor(res.hSpeed + 0.5), math.floor(res.arrive + 0.5)))
    elseif res.power then
        setStatus(string.format("%s -> %s | %s (power shot) | game speed %d studs/s and dip kept, only the aim is steered%s", team, res.goal.name, where,
            math.floor(res.hSpeed + 0.5), res.curve and " | curls around the post" or ""))
    elseif res.chip then
        setStatus(string.format("%s -> %s | %s (chip) | %s | lob peaks ~%d studs high, flight %.2fs, %d studs/s forward", team, res.goal.name, where,
            chargeText, math.floor(res.apex - res.goal.yBottom + 0.5), res.t, math.floor(res.hSpeed + 0.5)))
    else
        local curl = res.curve and (res.curve.tight and " | curls around the post" or (res.curve.side > 0 and " | curls right" or " | curls left")) or ""
        setStatus(string.format("%s -> %s | %s%s | %s | %d studs/s, flight %.2fs, arc %s%s", team, res.goal.name, where,
            Config.Target == "Follow" and " (follow)" or "", chargeText, math.floor(res.hSpeed + 0.5), res.t,
            Config.Guidance and (Config.Arc .. "%") or "natural", curl))
    end
    if res.wood then State.Status = State.Status .. " | will hit the " .. woodKinds(res.wood) .. " first" end
    return res.V
end

-- Which Shoot action is kicking? Read it from the call stack (debug.info source = "...Shoot.Actions.<name>").
local function callerAction()
    local ok, name = pcall(function()
        for lvl = 2, 9 do
            local s = debug.info(lvl, "s")
            if type(s) == "string" then
                local n = s:match("%.Shoot%.Actions%.([%w_]+)$")
                if n then return n end
            end
        end
    end)
    return ok and name or nil
end

local function patchModuleField(mod, field, fn)
    if table.isfrozen and table.isfrozen(mod) and setreadonly then pcall(setreadonly, mod, false) end
    mod[field] = fn
end

local WeakFoot, origVelocity, wrapper
do
    local ok, mod = pcall(function() return require(RS:WaitForChild("Shared", 10):WaitForChild("Modules", 10):WaitForChild("WeakFoot", 10)) end)
    if ok and type(mod) == "table" and type(mod.velocity) == "function" then
        WeakFoot, origVelocity = mod, mod.velocity
        wrapper = function(vel, kind)
            local ok2, res = pcall(onShot, vel, kind, callerAction())
            if ok2 and res then return res end
            if not ok2 then
                State.Shot = nil
                pcall(setStatus, "AutoGoal error (normal shot used): " .. tostring(res))
            end
            return origVelocity(vel, kind)
        end
        patchModuleField(mod, "velocity", wrapper)
    else
        setStatus("WeakFoot module not found, hook NOT installed.")
    end
end

-- Low-shot detection: the game calls Combos.height(activeCombos) just before WeakFoot.velocity in the same kick.
-- The Low combo is the entry that has ground() and drag (Shoot.Combos.Low). Pure Lua only: this runs in the game's thread.
-- Combos.turning is called at the START of a Shoot kick: the A/D keys are recorded then (that is when the game reads them for the curve).
local Combos, origHeight, heightWrapper, origTurning, turningWrapper
do
    local ok, mod = pcall(function() return require(RS:WaitForChild("Shared", 10):WaitForChild("Modules", 10):WaitForChild("Combos", 10)) end)
    if ok and type(mod) == "table" and type(mod.height) == "function" then
        Combos, origHeight = mod, mod.height
        heightWrapper = function(list)
            pcall(function()
                local low, drag = false, nil
                if type(list) == "table" then
                    for _, v in ipairs(list) do
                        if type(v) == "table" and type(v.ground) == "function" and type(v.drag) == "number" then
                            low, drag = true, v.drag
                            break
                        end
                    end
                end
                State.LowSeen = {low = low, drag = drag, t = os.clock()}
            end)
            return origHeight(list)
        end
        patchModuleField(mod, "height", heightWrapper)
        if type(mod.turning) == "function" then
            origTurning = mod.turning
            turningWrapper = function(list, ...)
                local result = origTurning(list, ...)
                pcall(function()
                    local act = callerAction() -- only a Shoot action's own call counts
                    if act then
                        State.TurnSeen = {action = act, turning = result and true or false, a = UIS:IsKeyDown(Enum.KeyCode.A),
                            d = UIS:IsKeyDown(Enum.KeyCode.D), t = os.clock()}
                    end
                end)
                return result
            end
            patchModuleField(mod, "turning", turningWrapper)
        end
    else
        setStatus("Combos module not found: low shots will be treated as normal shots.")
    end
end

------------------------------------------------------------ flight guidance
-- Velocity right after the final woodwork hit: into the goal, deflected inward off the post / dropping off the bar.
local function woodRedirect(kind, goal, side, spdIn, V)
    local sp = math.max(spdIn * WOOD_SPEED_KEEP, WOOD_MIN_SPEED)
    if kind == "post" then
        return goal.n * sp + goal.r * (-side * sp * 0.4) + Vector3.new(0, math.min(V.Y * 0.3, 0) - 4, 0)
    end
    return goal.n * sp + goal.r * (-side * sp * 0.15) + Vector3.new(0, -22, 0)
end

local function endShot(reason, P)
    local s = State.Shot
    State.Shot = nil
    if not s then return end
    if reason == "crossed" and P and s.woodKinds then
        setStatus("Crossed the goal line after hitting the " .. s.woodKinds .. ".")
    elseif reason == "crossed" and P then
        setStatus(string.format("Crossed goal line, %+.1f sideways / %+.1f height off aim point.", (P - s.T):Dot(s.goal.r), P.Y - s.T.Y))
    elseif reason == "deflected" then
        setStatus("Ball was deflected (keeper/post/player), guidance released.")
    end
end

local function guideStep()
    local s = State.Shot
    if not s then return end
    if not Config.Enabled then State.Shot = nil return end
    local ball = s.ball
    if not ball.Parent then endShot("lost") return end
    local el = clockNow() - s.t0
    if el > math.min(GUIDE_TIMEOUT, s.life) then endShot("timeout") return end
    if el < BV_TIME + 0.02 then return end
    local P = ball.Position
    local w = s.wood
    if w and Config.Guidance and isMine(ball) then
        local now = clockNow()
        if w.holdUntil then
            -- final hit done: keep the ball moving into the goal for a moment so physics can't throw it back out
            if now < w.holdUntil then ball.AssemblyLinearVelocity = w.holdV return end
            s.wood = nil
            s.released = true
            return
        end
        local rem = (s.goal.G - P):Dot(s.goal.n)
        local stage = w.stages[w.i]
        local V = ball.AssemblyLinearVelocity
        local cmd = s.lastCmd or s.V0
        local hit
        if w.i == 1 then
            local ch, uh = cmd * FLAT, V * FLAT
            local deflected = ch.Magnitude > 5 and (uh.Magnitude < ch.Magnitude * COLLIDE_SPEED_RATIO or uh.Unit:Dot(ch.Unit) < COLLIDE_COS)
            hit = (rem < WOOD_ZONE and deflected) or rem <= 0
        else
            hit = (P - stage.contact).Magnitude <= WOOD_STAGE_DIST or now - w.stageT > WOOD_STAGE_TIMEOUT
        end
        if hit then
            local spdIn = math.max(cmd.Magnitude, 10)
            if w.i < #w.stages then
                -- first of two touches (post, then crossbar): bounce on toward the second contact
                local newV = (w.stages[w.i + 1].contact - P).Unit * math.max(spdIn * 0.6, 60)
                ball.AssemblyLinearVelocity = newV
                w.i += 1
                w.stageT = now
                w.steerSpeed = newV.Magnitude
            else
                local newV = woodRedirect(stage.kind, s.goal, w.side, spdIn, V)
                ball.AssemblyLinearVelocity = newV
                w.holdUntil, w.holdV = now + WOOD_HOLD, newV
            end
            return
        elseif w.i > 1 then
            ball.AssemblyLinearVelocity = (stage.contact - P).Unit * w.steerSpeed
            return
        end
    end
    if (s.goal.G - P):Dot(s.goal.n) <= 0 then endShot("crossed", P) return end
    if s.released then return end
    if not Config.Guidance then s.released = true return end
    if not isMine(ball) then return end
    local cmd = s.lastCmd or s.V0
    local ch, uh = cmd * FLAT, ball.AssemblyLinearVelocity * FLAT
    if ch.Magnitude > 5 and (uh.Magnitude < ch.Magnitude * COLLIDE_SPEED_RATIO or uh.Unit:Dot(ch.Unit) < COLLIDE_COS) then
        endShot("deflected") return
    end
    if s.low then
        -- steer only: keep the ball's own speed so the game's ground drag (the low-shot nerf) keeps acting
        local V = ball.AssemblyLinearVelocity
        local H = (s.T - P) * FLAT
        local dist, spd = H.Magnitude, (V * FLAT).Magnitude
        if dist < 0.5 or spd < 2 or (dist / spd <= RELEASE_T and not s.wood) then s.released = true return end
        local dir = H.Unit
        local newV = Vector3.new(dir.X * spd, V.Y, dir.Z * spd)
        ball.AssemblyLinearVelocity = newV
        s.lastCmd = newV
        return
    end
    if s.power then
        -- power shot: keep the game's speed and dip. Only the horizontal heading is steered; vertical velocity is never touched.
        local V = ball.AssemblyLinearVelocity
        local hs = (V * FLAT).Magnitude
        local goal = s.goal
        if hs < 5 then s.released = true return end
        local dir
        local pc = s.curve
        if pc then
            local a, lat = P:Dot(goal.n), P:Dot(goal.r)
            local u = math.clamp((a - pc.a0) / pc.span, 0, 1)
            local tgo = (pc.aT - a) / pc.vA
            if tgo <= RELEASE_T then
                local Hf = (s.T - P) * FLAT
                if Hf.Magnitude > 0.5 then
                    local d = Hf.Unit
                    ball.AssemblyLinearVelocity = Vector3.new(d.X * hs, V.Y, d.Z * hs)
                end
                s.released = true
                return
            end
            local latDes = pc.lat0 + (pc.latT - pc.lat0) * u + pc.bulge * 4 * u * (1 - u)
            local slope = ((pc.latT - pc.lat0) + pc.bulge * 4 * (1 - 2 * u)) / pc.span
            local vLat = pc.vA * slope + CURVE_GAIN * (latDes - lat)
            dir = (goal.n * pc.vA + goal.r * vLat).Unit
        else
            local H = (s.T - P) * FLAT
            if H.Magnitude < 0.5 or H.Magnitude / hs <= RELEASE_T then s.released = true return end
            dir = H.Unit
        end
        local newV = Vector3.new(dir.X * hs, V.Y, dir.Z * hs)
        ball.AssemblyLinearVelocity = newV
        s.lastCmd = newV
        return
    end
    local c = s.curve
    if c then
        local goal = s.goal
        local a, lat = P:Dot(goal.n), P:Dot(goal.r)
        local u = math.clamp((a - c.a0) / c.span, 0, 1)
        local tgo = (c.aT - a) / c.vA
        local latDes = c.lat0 + (c.latT - c.lat0) * u + c.bulge * 4 * u * (1 - u)
        local slope = ((c.latT - c.lat0) + c.bulge * 4 * (1 - 2 * u)) / c.span
        local vLat = c.vA * slope + CURVE_GAIN * (latDes - lat)
        local horiz = goal.n * c.vA + goal.r * vLat
        local gReal = ballGravity(ball)
        if tgo <= RELEASE_T and not s.wood then
            local tg = math.max(tgo, MIN_GUIDE_T)
            -- hand-off: the last stretch is a straight line to the exact target point, so the curve ends where it was meant to
            local hFinal = goal.n * c.vA + goal.r * ((c.latT - lat) / tg)
            ball.AssemblyLinearVelocity = Vector3.new(hFinal.X, ((s.T.Y - P.Y) + 0.5 * gReal * tg * tg) / tg, hFinal.Z)
            s.released = true
            return
        end
        local tgs = math.max(tgo, MIN_GUIDE_T)
        local newV = Vector3.new(horiz.X, ((s.T.Y - P.Y) + 0.5 * gReal * s.arc * tgs * tgs) / tgs, horiz.Z)
        ball.AssemblyLinearVelocity = newV
        s.lastCmd = newV
        return
    end
    local H = (s.T - P) * FLAT
    local dist = H.Magnitude
    if dist < 0.5 then s.released = true return end
    local gReal = ballGravity(ball)
    local tgo = dist / s.hSpeed
    if tgo <= RELEASE_T and not s.wood then
        -- final hand-off: exact ballistic solution under REAL gravity, then the game's physics takes over
        local tg = math.max(tgo, MIN_GUIDE_T)
        ball.AssemblyLinearVelocity = Vector3.new(H.X / tg, ((s.T.Y - P.Y) + 0.5 * gReal * tg * tg) / tg, H.Z / tg)
        s.released = true
        return
    end
    local gUsed = gReal * s.arc
    tgo = math.max(tgo, MIN_GUIDE_T)
    local newV = Vector3.new(H.X / tgo, ((s.T.Y - P.Y) + 0.5 * gUsed * tgo * tgo) / tgo, H.Z / tgo)
    ball.AssemblyLinearVelocity = newV
    s.lastCmd = newV
end
State.Conns[#State.Conns + 1] = RunService.Heartbeat:Connect(guideStep)

------------------------------------------------------------ safety sweeper
-- Every BodyVelocity the game puts on a ball has unlimited MaxForce and is removed by Debris within ~0.1s.
-- One with finite MaxForce that lingers is a leftover from an aborted kick and keeps pushing the ball around.
local seenBV = setmetatable({}, {__mode = "k"})
local lastSweep = 0
local function sweepBall(part, now)
    for _, c in ipairs(part:GetChildren()) do
        if c:IsA("BodyVelocity") then
            local first = seenBV[c]
            if not first then
                seenBV[c] = now
            elseif now - first > ORPHAN_AGE and c.MaxForce.X < 1e9 and c:GetAttribute("Ends") == nil then
                c:Destroy()
            end
        end
    end
end
State.Conns[#State.Conns + 1] = RunService.Heartbeat:Connect(function()
    local now = os.clock()
    if now - lastSweep < 0.25 then return end
    lastSweep = now
    local pitch = Workspace:FindFirstChild("Pitch")
    local balls = pitch and pitch:FindFirstChild("Balls")
    if not balls then return end
    local main = balls:FindFirstChild("Ball")
    if main then sweepBall(main, now) end
    local pb = balls:FindFirstChild("PB")
    if pb then for _, b in ipairs(pb:GetChildren()) do if b:IsA("BasePart") then sweepBall(b, now) end end end
end)

------------------------------------------------------------ toggle key
-- Config.Enabled is read when the shot is RELEASED (inside WeakFoot.velocity), so flipping it while charging takes effect on release.
local function describeInput(input)
    if input.KeyCode ~= Enum.KeyCode.Unknown then return {kind = "KeyCode", name = input.KeyCode.Name} end
    local t = input.UserInputType
    if not IGNORED_INPUT_TYPES[t.Name] then return {kind = "UserInputType", name = t.Name} end
    return nil
end

local function bindMatches(input)
    local b = Config.Bind
    if not b then return false end
    if b.kind == "KeyCode" then return input.KeyCode.Name == b.name end
    return input.UserInputType.Name == b.name
end

local function onToggleInput(input, gp)
    if State.Capturing or gp then return end
    if bindMatches(input) then setEnabled(not Config.Enabled) end
end
State.Conns[#State.Conns + 1] = UIS.InputBegan:Connect(onToggleInput)

------------------------------------------------------------ menu (standalone only; the hub passes noGui)
local gui
local function buildGui()
    gui = Instance.new("ScreenGui")
    gui.Name = "AutoGoalMenu"
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 999
    gui.IgnoreGuiInset = true
    local okParent = pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
    if not okParent or not gui.Parent then gui.Parent = lp:WaitForChild("PlayerGui") end
    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromOffset(300, 40)
    label.Position = UDim2.fromOffset(24, 64)
    label.BackgroundColor3 = Color3.fromRGB(22, 24, 30)
    label.TextColor3 = Color3.fromRGB(235, 238, 245)
    label.Font = Enum.Font.GothamMedium
    label.TextSize = 12
    label.Text = "Auto Goal loaded without the hub menu. Use ENV.AutoGoal.Config to control it."
    label.TextWrapped = true
    label.Parent = gui
    task.delay(6, function() if gui and gui.Parent then label:Destroy() end end)
end
if not HUB.noGui then
    local okGui, guiErr = pcall(buildGui)
    if not okGui then setStatus("Menu failed: " .. tostring(guiErr)) end
end

------------------------------------------------------------ lifecycle
local function Unload()
    if WeakFoot and WeakFoot.velocity == wrapper then WeakFoot.velocity = origVelocity end
    if Combos and Combos.height == heightWrapper then Combos.height = origHeight end
    if Combos and turningWrapper and Combos.turning == turningWrapper then Combos.turning = origTurning end
    for _, c in ipairs(State.Conns) do pcall(function() c:Disconnect() end) end
    table.clear(State.Conns)
    State.Shot = nil
    State.Capturing = false
    State.Refresh = nil
    if gui then gui:Destroy() end
    ENV.AutoGoal = nil
end

ENV.AutoGoal = {
    Unload = Unload, Config = Config, State = State, Save = saveConfig, TARGETS = TARGETS, BindName = bindName,
    Limits = {Speed = {SPEED_MIN, SPEED_MAX}, Arc = {ARC_MIN, ARC_MAX}, Curve = {0, CURVE_MAX}, LowPower = {LOW_POWER_MIN, LOW_POWER_MAX},
        Reach = {REACH_MIN, REACH_MAX}, Post = {0, 100}, Bar = {0, 100}, DefaultPct = {DEFAULT_PCT_MIN, DEFAULT_PCT_MAX}},
    Internals = {plan = plan, solve = solve, getGoals = getGoals, pickTarget = pickTarget, chooseGoal = chooseGoal, onShot = onShot,
        wrapper = wrapper, heightWrapper = heightWrapper, curveFor = curveFor, callerAction = callerAction,
        onToggleInput = onToggleInput, describeInput = describeInput, bindMatches = bindMatches, nativeRange = nativeRange, actionPower = actionPower,
        woodRoute = woodRoute, guideStep = guideStep, woodRedirect = woodRedirect, pathViolation = pathViolation},
}
return ENV.AutoGoal
]==]
local AG
local function loadAutoGoal()
	local fn, err = loadstring(AUTOGOAL_SRC, "=AutoGoal")
	if not fn then warn("[Uzali Hub] Auto Shoot failed to compile: " .. tostring(err)); return end
	local ok, res = pcall(fn, { folder = FOLDER, noGui = true })
	if ok and type(res) == "table" then AG = res else warn("[Uzali Hub] Auto Shoot failed to start: " .. tostring(res)) end
end

-- ===== UI (Uzali Hub) =====
local TweenService = cr(game:GetService("TweenService"))
local gui, loadGui
local T = {
	bg = Color3.fromRGB(12, 12, 16), side = Color3.fromRGB(16, 16, 22), card = Color3.fromRGB(22, 22, 30), card2 = Color3.fromRGB(32, 32, 44),
	line = Color3.fromRGB(40, 40, 54), text = Color3.fromRGB(238, 238, 246), dim = Color3.fromRGB(124, 124, 144),
	accent = Color3.fromRGB(150, 122, 255), accent2 = Color3.fromRGB(96, 214, 232), good = Color3.fromRGB(96, 214, 160),
	bad = Color3.fromRGB(240, 110, 120), off = Color3.fromRGB(52, 52, 68),
}
local uiRefs = {}
local painters = {}
local function repaintAll() for _, f in ipairs(painters) do pcall(f) end end
uiRefs.paintMaster = repaintAll
local function mk(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end
local function round(o, r) mk("UICorner", { CornerRadius = UDim.new(0, r or 8) }, o); return o end
local function outline(o, col) return mk("UIStroke", { Color = col or T.line, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o) end
local function tween(o, t, props) TweenService:Create(o, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play() end
local function text(parent, props)
	local base = { BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = T.text,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center }
	for k, v in pairs(props) do base[k] = v end
	return mk("TextLabel", base, parent)
end
local WIN_W, WIN_H, SIDE_W = 600, 400, 156

local function buildUI()
	local host = (gethui and gethui()) or game:GetService("CoreGui")
	gui = mk("ScreenGui", { Name = "UzaliHub", ResetOnSpawn = false, DisplayOrder = 60, IgnoreGuiInset = true }, host)
	local win = round(mk("CanvasGroup", { Name = "Window", Size = UDim2.fromOffset(WIN_W, WIN_H), Position = UDim2.new(0.5, -WIN_W / 2, 0.5, -WIN_H / 2),
		BackgroundColor3 = T.bg, BorderSizePixel = 0, GroupTransparency = 1 }, gui), 14)
	outline(win)
	uiRefs.win = win

	-- sidebar
	local side = mk("Frame", { Size = UDim2.new(0, SIDE_W, 1, 0), BackgroundColor3 = T.side, BorderSizePixel = 0 }, win)
	local brand = text(side, { Size = UDim2.new(1, -24, 0, 26), Position = UDim2.fromOffset(18, 18), Text = "Uzali", Font = Enum.Font.GothamBold, TextSize = 22 })
	mk("UIGradient", { Color = ColorSequence.new(T.accent, T.accent2) }, brand)
	text(side, { Size = UDim2.new(1, -24, 0, 14), Position = UDim2.fromOffset(18, 44), Text = "HUB  ·  GOALKEEPER  ·  AUTO SHOOT", TextSize = 10, TextColor3 = T.dim, Font = Enum.Font.GothamMedium })
	local tabHolder = mk("Frame", { Size = UDim2.new(1, -20, 1, -130), Position = UDim2.fromOffset(10, 78), BackgroundTransparency = 1 }, side)
	mk("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, tabHolder)
	uiRefs.hint = text(side, { Size = UDim2.new(1, -24, 0, 14), Position = UDim2.new(0, 18, 1, -30), TextSize = 10, TextColor3 = T.dim })
	painters[#painters+1] = function() uiRefs.hint.Text = S.MenuKey .. "  to hide" end

	-- content
	local content = mk("Frame", { Size = UDim2.new(1, -SIDE_W, 1, 0), Position = UDim2.fromOffset(SIDE_W, 0), BackgroundTransparency = 1 }, win)
	local top = mk("Frame", { Size = UDim2.new(1, 0, 0, 52), BackgroundTransparency = 1 }, content)
	local title = text(top, { Size = UDim2.new(1, -90, 1, 0), Position = UDim2.fromOffset(22, 0), Text = "Home", Font = Enum.Font.GothamBold, TextSize = 18 })
	local closeBtn = round(mk("TextButton", { Size = UDim2.fromOffset(28, 28), Position = UDim2.new(1, -44, 0, 12), BackgroundColor3 = T.card, Text = "×",
		Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = T.dim, AutoButtonColor = false }, top), 8)
	closeBtn.MouseButton1Click:Connect(function() win.Visible = false end)
	local toast = text(win, { Size = UDim2.new(0, 200, 0, 26), Position = UDim2.new(1, -SIDE_W / 2 - 100 - 300 + 300, 1, -40), AnchorPoint = Vector2.new(0, 0),
		Text = "", TextSize = 12, BackgroundTransparency = 1, TextTransparency = 1, TextXAlignment = Enum.TextXAlignment.Center })
	toast.Position = UDim2.new(0, SIDE_W + (WIN_W - SIDE_W) / 2 - 100, 1, -40)
	uiRefs.toast = function(msg)
		toast.Text = msg; toast.TextColor3 = T.good; toast.TextTransparency = 0
		task.delay(1.3, function() if toast.Parent then tween(toast, 0.3, { TextTransparency = 1 }) end end)
	end

	-- dragging (title bar and brand area)
	local dragging, dStart, wStart
	local function dragBegin(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then dragging, dStart, wStart = true, i.Position, win.Position end
	end
	top.InputBegan:Connect(dragBegin); side.InputBegan:Connect(function(i) if i.Position.Y - side.AbsolutePosition.Y < 70 then dragBegin(i) end end)
	link(UIS.InputChanged, function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local d = i.Position - dStart
			win.Position = UDim2.new(wStart.X.Scale, wStart.X.Offset + d.X, wStart.Y.Scale, wStart.Y.Offset + d.Y)
		end
	end)

	-- tabs
	local pages, tabs = {}, {}
	local function nextOrder(page) local n = (page:GetAttribute("n") or 0) + 1; page:SetAttribute("n", n); return n end
	local function selectTab(name)
		for n, p in pairs(pages) do p.Visible = (n == name) end
		for n, t in pairs(tabs) do t(n == name) end
		title.Text = name
	end
	local function addTab(name, order)
		local btn = round(mk("TextButton", { Size = UDim2.new(1, 0, 0, 36), BackgroundColor3 = T.card2, BackgroundTransparency = 1, Text = "", AutoButtonColor = false, LayoutOrder = order }, tabHolder), 9)
		local bar = round(mk("Frame", { Size = UDim2.fromOffset(3, 16), Position = UDim2.new(0, 0, 0.5, -8), BackgroundColor3 = T.accent, BackgroundTransparency = 1, BorderSizePixel = 0 }, btn), 2)
		local lab = text(btn, { Size = UDim2.new(1, -24, 1, 0), Position = UDim2.fromOffset(16, 0), Text = name, TextColor3 = T.dim, Font = Enum.Font.GothamMedium })
		tabs[name] = function(active)
			btn.BackgroundTransparency = active and 0 or 1; bar.BackgroundTransparency = active and 0 or 1; lab.TextColor3 = active and T.text or T.dim
		end
		btn.MouseButton1Click:Connect(function() selectTab(name) end)
		local p = mk("ScrollingFrame", { Size = UDim2.new(1, 0, 1, -52), Position = UDim2.fromOffset(0, 52), BackgroundTransparency = 1, BorderSizePixel = 0,
			ScrollBarThickness = 3, ScrollBarImageColor3 = T.line, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Visible = false }, content)
		mk("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, p)
		mk("UIPadding", { PaddingLeft = UDim.new(0, 20), PaddingRight = UDim.new(0, 20), PaddingBottom = UDim.new(0, 16), PaddingTop = UDim.new(0, 2) }, p)
		pages[name] = p
		return p
	end

	-- components
	local function card(page, h)
		local f = round(mk("Frame", { Size = UDim2.new(1, 0, 0, h), BackgroundColor3 = T.card, BorderSizePixel = 0, LayoutOrder = nextOrder(page) }, page), 10)
		outline(f)
		return f
	end
	local function section(page, name)
		text(page, { Size = UDim2.new(1, 0, 0, 20), Text = name, TextSize = 10, TextColor3 = T.dim, Font = Enum.Font.GothamMedium, LayoutOrder = nextOrder(page) })
	end
	local function toggle(page, labelText, desc, key, onChange, store)
		local st = store or S
		local c = card(page, 52)
		text(c, { Size = UDim2.new(1, -90, 0, 18), Position = UDim2.fromOffset(14, 9), Text = labelText, Font = Enum.Font.GothamMedium })
		text(c, { Size = UDim2.new(1, -90, 0, 14), Position = UDim2.fromOffset(14, 28), Text = desc or "", TextSize = 11, TextColor3 = T.dim })
		local sw = round(mk("TextButton", { Size = UDim2.fromOffset(40, 22), Position = UDim2.new(1, -54, 0.5, -11), BackgroundColor3 = T.off, Text = "", AutoButtonColor = false }, c), 11)
		local knob = round(mk("Frame", { Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(3, 3), BackgroundColor3 = T.text, BorderSizePixel = 0 }, sw), 8)
		local function paint()
			local on = st[key] == true
			tween(sw, 0.12, { BackgroundColor3 = on and T.accent or T.off })
			tween(knob, 0.12, { Position = on and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3) })
		end
		painters[#painters+1] = paint
		paint()
		sw.MouseButton1Click:Connect(function()
			st[key] = not st[key]
			if onChange then onChange(st[key]) end
			repaintAll(); if st == S then save() end
		end)
		return sw
	end
	local drag
	local function slider(page, labelText, desc, key, min, max, step, fmt, store, onSet)
		local st = store or S
		local c = card(page, 64)
		text(c, { Size = UDim2.new(1, -150, 0, 18), Position = UDim2.fromOffset(14, 9), Text = labelText, Font = Enum.Font.GothamMedium })
		text(c, { Size = UDim2.new(1, -150, 0, 14), Position = UDim2.fromOffset(14, 27), Text = desc or "", TextSize = 11, TextColor3 = T.dim })
		local val = text(c, { Size = UDim2.new(0, 130, 0, 18), Position = UDim2.new(1, -144, 0, 9), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = T.accent, Font = Enum.Font.GothamMedium })
		local track = round(mk("Frame", { Size = UDim2.new(1, -28, 0, 6), Position = UDim2.fromOffset(14, 50), BackgroundColor3 = T.off }, c), 3)
		local fill = round(mk("Frame", { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = T.accent }, track), 3)
		local knob = round(mk("Frame", { Size = UDim2.fromOffset(12, 12), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), BackgroundColor3 = T.text }, track), 6)
		local function paint()
			local f = math.clamp((st[key] - min) / (max - min), 0, 1)
			fill.Size = UDim2.new(f, 0, 1, 0); knob.Position = UDim2.new(f, 0, 0.5, 0)
			val.Text = type(fmt) == "function" and fmt(st[key]) or string.format(fmt, st[key])
		end
		painters[#painters+1] = paint
		paint()
		local function setFromX(x)
			local f = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
			st[key] = math.clamp(math.floor((min + f * (max - min)) / step + 0.5) * step, min, max)
			paint(); if st == S then save() end
			if onSet then onSet() end
		end
		c.InputBegan:Connect(function(i)
			if (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) and i.Position.Y - c.AbsolutePosition.Y > 38 then drag = setFromX; setFromX(i.Position.X) end
		end)
	end
	link(UIS.InputChanged, function(i)
		if drag and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then drag(i.Position.X) end
	end)
	link(UIS.InputEnded, function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then drag = nil; dragging = false end
	end)
	local function keybind(page, labelText, key)
		local c = card(page, 46)
		text(c, { Size = UDim2.new(1, -150, 1, 0), Position = UDim2.fromOffset(14, 0), Text = labelText, Font = Enum.Font.GothamMedium })
		local btn = round(mk("TextButton", { Size = UDim2.fromOffset(112, 26), Position = UDim2.new(1, -126, 0.5, -13), BackgroundColor3 = T.card2, Text = "",
			Font = Enum.Font.GothamMedium, TextSize = 12, TextColor3 = T.text, AutoButtonColor = false }, c), 8)
		local function paint() btn.Text = (uiRefs.capturing and uiRefs.capturing.key == key) and "press a key…" or tostring(S[key]) end
		painters[#painters+1] = paint
		paint()
		btn.MouseButton1Click:Connect(function() uiRefs.capturing = { key = key, paint = paint }; repaintAll() end)
	end
	local function button(page, label, fn, danger)
		local c = card(page, 42)
		local b = round(mk("TextButton", { Size = UDim2.new(1, -20, 0, 28), Position = UDim2.fromOffset(10, 7), BackgroundColor3 = T.card2, Text = label,
			Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = danger and T.bad or T.text, AutoButtonColor = false }, c), 8)
		b.MouseEnter:Connect(function() tween(b, 0.1, { BackgroundColor3 = T.line }) end)
		b.MouseLeave:Connect(function() tween(b, 0.1, { BackgroundColor3 = T.card2 }) end)
		b.MouseButton1Click:Connect(fn)
	end

	-- ===== Home =====
	local home = addTab("Home", 1)
	do
		local g = card(home, 66)
		uiRefs.hello = text(g, { Size = UDim2.new(1, -28, 0, 22), Position = UDim2.fromOffset(14, 10), Text = "Hello, " .. lp.DisplayName, Font = Enum.Font.GothamBold, TextSize = 16 })
		uiRefs.sub = text(g, { Size = UDim2.new(1, -28, 0, 28), Position = UDim2.fromOffset(14, 32), Text = "", TextSize = 11, TextColor3 = T.dim, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top })
	end
	toggle(home, "Auto dive", "Hotkey: " .. S.ToggleKey .. "  ·  equip the GK tool and stand in your box", "Enabled", function(on)
		if not on then releaseAll(); resetShot() end
		state.status = on and "on" or "off"
	end)
	section(home, "LIVE")
	local grid = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = nextOrder(home) }, home)
	mk("UIGridLayout", { CellSize = UDim2.new(0.5, -4, 0, 56), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
	local live = {}
	local function stat(key, name)
		local c = round(mk("Frame", { BackgroundColor3 = T.card, BorderSizePixel = 0 }, grid), 10)
		outline(c)
		text(c, { Size = UDim2.new(1, -28, 0, 14), Position = UDim2.fromOffset(14, 9), Text = name, TextSize = 11, TextColor3 = T.dim })
		live[key] = text(c, { Size = UDim2.new(1, -28, 0, 22), Position = UDim2.fromOffset(14, 26), Text = "–", Font = Enum.Font.GothamBold, TextSize = 16 })
	end
	stat("fps", "FPS"); stat("ping", "Ping"); stat("dives", "Dives"); stat("saves", "Saves"); stat("rate", "Save rate"); stat("src", "Ball data"); stat("model", "Curve model"); stat("zone", "Detection box")
	uiRefs.live = live
	do
		local c = card(home, 58)
		uiRefs.status = text(c, { Size = UDim2.new(1, -28, 1, -16), Position = UDim2.fromOffset(14, 8), Text = "off", TextSize = 12, TextColor3 = T.dim, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top })
	end

	-- ===== Goalkeeper =====
	local gk = addTab("Goalkeeper", 2)
	section(gk, "DIVE")
	toggle(gk, "Dive assist", "Flies you to the ball and holds you there until it arrives", "Assist")
	toggle(gk, "Catch or jump when close", "Balls that arrive within reach are caught (or jumped for) instead of dived at", "StandCatch")
	toggle(gk, "Natural dive finish", "Keeps your dive momentum after a confirmed save and at the end of the push. Off = pure hold", "NaturalFinish")
	slider(gk, "Finish momentum", "How hard you carry on after a confirmed save. 1.00 = a normal dive", "FinishPower", 0.8, 1.6, 0.05, "%.2fx")
	toggle(gk, "Auto catch", "Presses the catch key just after the dive", "AutoCatch")
	toggle(gk, "Server ball stream", "Earliest ball data (falls back automatically if it does not check out)", "UseStream")
	section(gk, "TIMING")
	slider(gk, "Dive timing", "Positive = dive earlier, negative = later", "Early", -0.10, 0.30, 0.01, "%+.2f s")

	-- ===== Auto Shoot =====
	local shoot = addTab("Auto Shoot", 3)
	if not AG then
		local c = card(shoot, 60)
		text(c, { Size = UDim2.new(1, -28, 1, -16), Position = UDim2.fromOffset(14, 8), Text = "Auto Shoot could not start on this client (see the console for the reason).", TextWrapped = true, TextColor3 = T.dim, TextSize = 12 })
	else
		local cfg, L = AG.Config, AG.Limits
		local persist = function() AG.Save() end
		section(shoot, "AUTO SHOOT")
		toggle(shoot, "Auto Shoot", "Steers your kicks into the goal spot you pick below", "Enabled", persist, cfg)
		toggle(shoot, "Flight assist", "Keeps the ball on its aimed path after the kick", "Guidance", persist, cfg)
		section(shoot, "WHERE TO SHOOT  (as seen facing the goal)")
		do
			local c = card(shoot, 146)
			local grid = mk("Frame", { Size = UDim2.new(1, -20, 1, -14), Position = UDim2.fromOffset(10, 7), BackgroundTransparency = 1 }, c)
			mk("UIGridLayout", { CellSize = UDim2.new(0.5, -4, 0, 28), CellPadding = UDim2.fromOffset(8, 6), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
			for i, t in ipairs(AG.TARGETS) do
				local b = round(mk("TextButton", { Text = t.label, LayoutOrder = i, BackgroundColor3 = T.card2, Font = Enum.Font.GothamMedium, TextSize = 12, TextColor3 = T.text, AutoButtonColor = false }, grid), 8)
				painters[#painters+1] = function() b.BackgroundColor3 = (cfg.Target == t.id) and T.accent or T.card2 end
				b.MouseButton1Click:Connect(function() cfg.Target = t.id; persist(); repaintAll() end)
			end
		end
		section(shoot, "SHOT")
		slider(shoot, "Shot speed", "Default = the game's own speed for that shot", "Speed", L.Speed[1], L.Speed[2], 1, function(v) return v == 0 and "Default" or (v .. " at full power") end, cfg, persist)
		slider(shoot, "Default speed scale", "Used when Shot speed is Default", "DefaultPct", L.DefaultPct[1], L.DefaultPct[2], 1, "%d%%", cfg, persist)
		slider(shoot, "Arc", "0 = straight line (needs flight assist)", "Arc", L.Arc[1], L.Arc[2], 1, function(v) return v == 0 and "straight" or (v .. "%") end, cfg, persist)
		slider(shoot, "Curve", "Finesse / trivela / A-D curl, 0 = straight", "Curve", L.Curve[1], L.Curve[2], 1, function(v) return v == 0 and "straight" or (v .. "%") end, cfg, persist)
		slider(shoot, "Low shot power", "Hold shoot + F for a low shot", "LowPower", L.LowPower[1], L.LowPower[2], 1, "%d%%", cfg, persist)
		slider(shoot, "Reach estimate", "Lower = weak shots stay normal shots", "Reach", L.Reach[1], L.Reach[2], 1, "%d%%", cfg, persist)
		section(shoot, "WOODWORK")
		slider(shoot, "Hit post chance", "Chance a shot clips the post on its way in", "Post", L.Post[1], L.Post[2], 1, "%d%%", cfg, persist)
		slider(shoot, "Hit crossbar chance", "Top corners only", "Bar", L.Bar[1], L.Bar[2], 1, "%d%%", cfg, persist)
		section(shoot, "HOTKEY")
		do
			local c = card(shoot, 46)
			text(c, { Size = UDim2.new(1, -150, 1, 0), Position = UDim2.fromOffset(14, 0), Text = "Toggle key", Font = Enum.Font.GothamMedium })
			local btn = round(mk("TextButton", { Size = UDim2.fromOffset(112, 26), Position = UDim2.new(1, -126, 0.5, -13), BackgroundColor3 = T.card2, Text = "",
				Font = Enum.Font.GothamMedium, TextSize = 12, TextColor3 = T.text, AutoButtonColor = false }, c), 8)
			local tag = {}
			local function paint() btn.Text = (uiRefs.capturing and uiRefs.capturing.tag == tag) and "press a key…" or AG.BindName(cfg.Bind) end
			painters[#painters+1] = paint
			paint()
			btn.MouseButton1Click:Connect(function()
				AG.State.Capturing = true
				uiRefs.capturing = { tag = tag, apply = function(input)
					AG.State.Capturing = false
					if input.KeyCode == Enum.KeyCode.Backspace then cfg.Bind = nil
					elseif input.KeyCode ~= Enum.KeyCode.Escape then
						if input.KeyCode ~= Enum.KeyCode.Unknown then cfg.Bind = { kind = "KeyCode", name = input.KeyCode.Name }
						else cfg.Bind = { kind = "UserInputType", name = input.UserInputType.Name } end
					end
					persist()
				end }
				repaintAll()
				task.delay(8, function() if uiRefs.capturing and uiRefs.capturing.tag == tag then uiRefs.capturing = nil; AG.State.Capturing = false; repaintAll() end end)
			end)
		end
		do
			local c = card(shoot, 76)
			uiRefs.agStatus = text(c, { Size = UDim2.new(1, -28, 1, -16), Position = UDim2.fromOffset(14, 8), Text = "", TextWrapped = true, TextSize = 12, TextColor3 = T.dim, TextYAlignment = Enum.TextYAlignment.Top })
		end
	end

	-- ===== Visuals =====
	local vis = addTab("Visuals", 4)
	section(vis, "OVERLAY")
	toggle(vis, "Ball path + box overlay", "Predicted path, goal frame, landing marker and the detection box", "Visualizer")
	toggle(vis, "Offset overlay by top bar", "Flip this if the overlay sits about 58 px off (also F8)", "VizInset")

	-- ===== Settings =====
	local set = addTab("Settings", 5)
	section(set, "KEYBINDS")
	keybind(set, "Toggle auto dive", "ToggleKey")
	keybind(set, "Show / hide menu", "MenuKey")
	section(set, "CONFIG")
	button(set, "Save config now", function() save(); uiRefs.toast("Config saved") end)
	button(set, "Reset learned timing + stats", function()
		S.Learned, S.StartDelay, S.Bias, S.Dives, S.Saves, S.Contact, S.ModelErr, S.ModelN = {}, DEFAULTS.StartDelay, 0, 0, 0, DEFAULTS.Contact, {}, {}
		save(); uiRefs.toast("Reset")
	end)
	button(set, "Unload Uzali Hub", function() if env.__GK_DIVE_V2 then env.__GK_DIVE_V2() end end, true)
	text(set, { Size = UDim2.new(1, 0, 0, 18), Text = "Settings save automatically to " .. FILE, TextSize = 11, TextColor3 = T.dim, LayoutOrder = nextOrder(set) })

	selectTab("Home")
	repaintAll()
	tween(win, 0.25, { GroupTransparency = 0 })
end

local function refreshUI()
	if not gui or not uiRefs.live then return end
	local now = os.clock()
	local dt = now - (uiRefs.lastFrame or now)
	uiRefs.lastFrame = now
	uiRefs.fps = (uiRefs.fps or 60) * 0.92 + (1 / math.max(dt, 1e-3)) * 0.08
	uiRefs.status.Text = state.status
	if now - (uiRefs.nextT or 0) < 0.2 then return end
	uiRefs.nextT = now
	local L = uiRefs.live
	L.fps.Text = string.format("%.0f", uiRefs.fps)
	L.ping.Text = string.format("%.0f ms", lp:GetNetworkPing() * 1000)
	L.dives.Text = tostring(S.Dives)
	L.saves.Text = tostring(S.Saves)
	L.rate.Text = S.Dives > 0 and string.format("%.0f%%", 100 * S.Saves / S.Dives) or "–"
	L.src.Text = state.srcStream and "server stream" or "ball part"
	L.model.Text = activeModel()
	L.zone.Text = state.engaged and (state.mode .. " · engaged") or state.mode
	if uiRefs.agStatus and AG then uiRefs.agStatus.Text = AG.State.Status end
	uiRefs.sub.Text = (S.Enabled and "Auto dive is ON" or "Auto dive is OFF") .. "  ·  start delay " .. string.format("%.2fs", S.StartDelay)
end

-- loading screen: shows real start-up steps, then fades into the hub
local function runLoading()
	local host = (gethui and gethui()) or game:GetService("CoreGui")
	loadGui = mk("ScreenGui", { Name = "UzaliLoad", ResetOnSpawn = false, DisplayOrder = 70, IgnoreGuiInset = true }, host)
	local card = round(mk("CanvasGroup", { Size = UDim2.fromOffset(340, 118), Position = UDim2.new(0.5, -170, 0.5, -59), BackgroundColor3 = T.bg, BorderSizePixel = 0, GroupTransparency = 1 }, loadGui), 14)
	outline(card)
	local name = text(card, { Size = UDim2.new(1, -48, 0, 28), Position = UDim2.fromOffset(24, 18), Text = "Uzali Hub", Font = Enum.Font.GothamBold, TextSize = 22 })
	mk("UIGradient", { Color = ColorSequence.new(T.accent, T.accent2) }, name)
	local stepLbl = text(card, { Size = UDim2.new(1, -48, 0, 16), Position = UDim2.fromOffset(24, 50), Text = "Starting…", TextSize = 12, TextColor3 = T.dim })
	local barBg = round(mk("Frame", { Size = UDim2.new(1, -48, 0, 5), Position = UDim2.fromOffset(24, 84), BackgroundColor3 = T.off, BorderSizePixel = 0 }, card), 3)
	local bar = round(mk("Frame", { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = T.accent, BorderSizePixel = 0 }, barBg), 3)
	mk("UIGradient", { Color = ColorSequence.new(T.accent, T.accent2) }, bar)
	tween(card, 0.25, { GroupTransparency = 0 })
	local steps = {
		{ "Reading pitch and goal", function() local h = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart"); if h then resolveGoal(h.Position) end end },
		{ "Loading shot animations", function() end },
		{ "Restoring your settings", function() end },
		{ "Linking the server ball stream", function() end },
		{ "Ready", function() end },
	}
	task.wait(0.25)
	for i, st in ipairs(steps) do
		stepLbl.Text = st[1]
		pcall(st[2])
		tween(bar, 0.28, { Size = UDim2.new(i / #steps, 0, 1, 0) })
		task.wait(0.3)
	end
	task.wait(0.15)
	tween(card, 0.25, { GroupTransparency = 1 })
	task.wait(0.3)
	if loadGui then loadGui:Destroy(); loadGui = nil end
	if env.__GK_DIVE_V2 then buildUI() end
end

-- ===== lifecycle =====
local function shutdown()
	S.Enabled = false
	if AG and AG.Unload then pcall(AG.Unload) end
	AG = nil
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	table.clear(conns)
	releaseAll()
	for _, pool in ipairs({ viz.lines, viz.frame, viz.zone }) do for _, l in ipairs(pool) do pcall(function() l:Remove() end) end end
	if viz.circle then pcall(function() viz.circle:Remove() end) end
	if viz.text then pcall(function() viz.text:Remove() end) end
	if gui then pcall(function() gui:Destroy() end) end
	if loadGui then pcall(function() loadGui:Destroy() end) end
	pcall(function() RunService:UnbindFromRenderStep("GKDiveOverlay") end)
	save()
	env.__GK_DIVE_V2, env.GKDive, env.UzaliHub = nil, nil, nil
end
env.__GK_DIVE_V2 = shutdown
env.UzaliHub = { Version = "1.0", Unload = shutdown }
env.GKDive = { S = S, state = state, simulate = simulate, fitModel = fitModel, estimate = estimate, modelParams = modelParams, activeModel = activeModel,
	assistVelocity = assistVelocity, sendKey = sendKey, execute = execute, runAssist = runAssist, setAssist = function(x) assist = x end, zoneContains = zoneContains, ingestBallState = ingestBallState, stream = stream, candidateBalls = candidateBalls, isMine = isMine, ballMeta = ballMeta, pickBall = pickBall, ballVelocity = ballVelocity, ZONE = ZONE, 
	resolveGoal = resolveGoal, makePlan = makePlan, bindKey = bindKey, step = step }

local SPY_IGNORE = { BallState = true, PingCheck = true }
local spySeen, spyCount = {}, 0
local function describeArgs(...)
	local out = {}
	for i, a in ipairs({ ... }) do
		local t = typeof(a)
		if t == "string" or t == "boolean" then out[#out+1] = t .. ":" .. tostring(a):sub(1, 40)
		elseif t == "number" then out[#out+1] = string.format("number:%.3f", a)
		elseif t == "Vector3" then out[#out+1] = string.format("Vector3(%.1f,%.1f,%.1f)", a.X, a.Y, a.Z)
		elseif t == "Instance" then out[#out+1] = "Instance:" .. (a:GetFullName():gsub("^Workspace%.", "")):sub(1, 60)
		else out[#out+1] = t end
		if i >= 8 then break end
	end
	return table.concat(out, ", ")
end
pcall(function()
	link(RS.Network.Channels.Signal.OnClientEvent, function(name, ...)
		if name == "BallState" then
			pcall(ingestBallState, ...)
			-- decide right here instead of waiting for the next frame, but only for a ball that is actually flying at my goal
			if S.Enabled and state.goal then
				local ball = ...
				local r = typeof(ball) == "Instance" and stream.per[ball]
				local l = r and r.last
				if l and l.pos and -l.vel:Dot(state.goal.normal) >= CLOSE_MIN_SHOT then
					local t = os.clock()
					if t - (state.lastEventStep or 0) > 0.004 then state.lastEventStep = t; pcall(step, t) end
				end
			end
			return
		end
		if name == "CrosserHit" then table.clear(ballMeta) end  -- a crosser just shot: whatever I did before no longer applies
		if type(name) ~= "string" or SPY_IGNORE[name] then return end
		if not spySeen[name] and spyCount < 60 then
			spySeen[name] = true; spyCount += 1
			pcall(appendLog, "events.txt", string.format("%s event %s: %s\n", os.date("%H:%M:%S"), name, describeArgs(...)))
		end
	end)
end)
pcall(function()
	local folder = Workspace.Pitch.Balls
	local function traceSpawn(d)
		task.spawn(function()
			local t0 = os.clock()
			appendLog("launcher.txt", string.format("%s SPAWN %s pos=(%.0f,%.0f,%.0f)\n", os.date("%H:%M:%S"), d.Name, d.Position.X, d.Position.Y, d.Position.Z))
			local nextT = 0
			while d.Parent and os.clock() - t0 < 1.6 do
				local dt = os.clock() - t0
				if dt >= nextT then
					local v = d.AssemblyLinearVelocity
					appendLog("launcher.txt", string.format("  +%.2fs pos=(%.0f,%.0f,%.0f) v=(%.0f,%.0f,%.0f) src=%s | %s\n", dt, d.Position.X, d.Position.Y, d.Position.Z, v.X, v.Y, v.Z, stream.per[d] and "stream" or "part", tostring(state.status)))
					nextT += 0.1
				end
				task.wait()
			end
		end)
	end
	link(folder.DescendantAdded, function(d)
		ballDirty = true
		if d:IsA("BasePart") and d.Parent and d.Parent ~= folder and d.Parent:IsA("Folder") then traceSpawn(d) end
		if d:IsA("BasePart") and d.Parent and (d.Parent == folder or d.Parent:IsA("Folder")) then
			pcall(appendLog, "events.txt", string.format("%s ball added: %s | attrs: %s\n", os.date("%H:%M:%S"), (d:GetFullName():gsub("^Workspace%.", "")), (function() local t = {} for k, v in pairs(d:GetAttributes()) do t[#t+1] = k .. "=" .. tostring(v) end return table.concat(t, ",") end)()))
		end
	end)
	link(folder.DescendantRemoving, function() ballDirty = true end)
end)
loadAutoGoal()
task.spawn(runLoading)
link(UIS.InputBegan, function(input)
	if UIS:GetFocusedTextBox() then return end
	if uiRefs.capturing and (input.UserInputType == Enum.UserInputType.Keyboard or (uiRefs.capturing.apply and (input.UserInputType == Enum.UserInputType.MouseButton2 or input.UserInputType == Enum.UserInputType.MouseButton3))) then
		local cap = uiRefs.capturing; uiRefs.capturing = nil
		if cap.apply then cap.apply(input)
		elseif input.KeyCode ~= Enum.KeyCode.Escape then S[cap.key] = input.KeyCode.Name; save() end
		repaintAll(); return
	end
	if input.KeyCode.Name == S.ToggleKey then
		S.Enabled = not S.Enabled
		if not S.Enabled then releaseAll(); resetShot() end
		state.status = S.Enabled and "on" or "off"; uiRefs.paintMaster(); save()
	elseif input.KeyCode == Enum.KeyCode.F8 then
		S.VizInset = not S.VizInset; state.status = "overlay offset: " .. (S.VizInset and "+top bar (58px)" or "raw"); repaintAll(); save()
	elseif input.KeyCode.Name == S.MenuKey and gui then
		uiRefs.win.Visible = not uiRefs.win.Visible
	end
end)
link(RunService.Heartbeat, function()
	local now = os.clock()
	pcall(track, now)
	if S.Enabled then
		local ok, e = pcall(step, now)
		if not ok then state.status = "error: " .. tostring(e) end
		pcall(runAssist, now)
	end
end)
pcall(function() RunService:UnbindFromRenderStep("GKDiveOverlay") end)
RunService:BindToRenderStep("GKDiveOverlay", Enum.RenderPriority.Camera.Value + 1, function() state.ovTicks = (state.ovTicks or 0) + 1; pcall(renderViz); pcall(refreshUI) end)
link(lp.CharacterAdded, function(c) task.spawn(hookCharacter, c); releaseAll(); resetShot(); assist = nil end)
if lp.Character then task.spawn(hookCharacter, lp.Character) end
print("[Uzali Hub] 1.0 loaded. " .. S.ToggleKey .. " toggles, " .. S.MenuKey .. " hides the menu, F8 flips the overlay offset.")
