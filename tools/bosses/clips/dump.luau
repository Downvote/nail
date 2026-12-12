-- Every pose of every boss clip, sampled for the offline clips, as JSON on stdout.
-- Usage (from the repo root): lune run tools/bosses/clips/dump <bossId> [fps] [chunks.json]
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local id = process.args[1] or "golem"
local fps = tonumber(process.args[2]) or 30
local BossAnim = luau.load(fs.readFile("src/shared/BossAnim.luau"), {
	debugName = "BossAnim",
	environment = { Vector3 = roblox.Vector3 },
})()

local function v(x: any)
	return { x.X, x.Y, x.Z }
end

local out = {
	fps = fps,
	length = BossAnim.LENGTH,
	clips = {},
	events = {},
	gravity = BossAnim.GRAVITY,
	burst_time = BossAnim.BURST_TIME,
	signature_every = BossAnim.SIGNATURE_EVERY,
}
for clip, length in BossAnim.LENGTH do
	local frames = {}
	for i = 0, math.ceil(length * fps) do
		local pose = BossAnim.pose(id, clip, math.min(i / fps, length))
		local bones = {}
		for name, turn in pose.bones do
			bones[name] = v(turn)
		end
		table.insert(frames, { root = v(pose.root), tilt = v(pose.tilt), bones = bones })
	end
	out.clips[clip] = frames
	out.events[clip] = BossAnim.events(id, clip)
end
-- the burst: velocity and spin of chunk i, from a JSON file {centre, chunks: [centre of each chunk]}
out.burst = {}
local centres = if process.args[3] then serde.decode("json", fs.readFile(process.args[3])) else {}
local centre = roblox.Vector3.new(table.unpack(centres.centre or { 0, 4, 0 }))
for i, at in centres.chunks or {} do
	local vel, spin = BossAnim.burst(i, centre, roblox.Vector3.new(at[1], at[2], at[3]))
	table.insert(out.burst, { v(vel), v(spin) })
end
print(serde.encode("json", out))
