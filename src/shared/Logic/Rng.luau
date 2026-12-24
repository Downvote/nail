--!strict
-- Seeded draws for a run. Every random thing in a run (each nail's
-- material, which boss nail glows next, a boss's patterns) is a draw from
-- the run's seed, a stream and a step, so the server and the client's
-- prediction get the same numbers without talking. The server picks the
-- seed; the client can't change it.

local Rng = {}

-- Streams keep different kinds of draws apart.
Rng.MATERIAL = 1
Rng.BOSS = 2
Rng.MARKET = 3
-- (4 was the Dowsing Rod's, gone with the Cauldron: not reused)
Rng.TOKEN = 5 -- whether a slab is an augment token (Logic/Run)
Rng.SECOND = 6 -- the Second Look augment's other roll of a slab
Rng.DOMINO = 7 -- whether the Domino augment takes the next slab too
Rng.TIDE = 8 -- whether a slab comes in at high tide or low (the Tide Potion)

local TWO_32 = 4294967296

-- a * b mod 2^32 for 32-bit a and b, without losing bits to doubles.
local function mul32(a: number, b: number): number
	local low = a * bit32.band(b, 0xFFFF)
	local high = bit32.band(a * bit32.rshift(b, 16), 0xFFFF) * 65536
	return (low + high) % TWO_32
end

-- A 32-bit integer hash (lowbias32): every input bit stirs every output bit.
local function mix(x: number): number
	x = bit32.bxor(x, bit32.rshift(x, 16))
	x = mul32(x, 0x7FEB352D)
	x = bit32.bxor(x, bit32.rshift(x, 15))
	x = mul32(x, 0x846CA68B)
	x = bit32.bxor(x, bit32.rshift(x, 16))
	return x
end

-- A draw in (0, 1]: never 0, so "luck / u" is always finite.
function Rng.unit(seed: number, stream: number, step: number): number
	local x = mix(bit32.bxor(seed % TWO_32, mul32(stream % TWO_32, 0x9E3779B9)))
	x = mix(bit32.bxor(x, mul32(step % TWO_32, 0x85EBCA6B)))
	return (x + 1) / TWO_32
end

-- A whole number from 1 to n.
function Rng.int(seed: number, stream: number, step: number, n: number): number
	return math.min(n, 1 + math.floor((Rng.unit(seed, stream, step) - 1e-12) * n))
end

-- A fresh seed from any number source (the server passes Random:NextNumber).
function Rng.newSeed(source: () -> number): number
	return 1 + math.floor(source() * (TWO_32 - 2))
end

return Rng
