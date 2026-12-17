--!strict
-- The calm background music (request: "Find calming background music as
-- well"): cosy fantasy ambience, soft medieval village tunes, warm guitar
-- and cello by a fire, pastoral piano and guitar. Client.Controllers.Music
-- plays them shuffled, one after another, quietly under the hits.
--
-- All are free, public Creator Store music from the library Roblox
-- licenses for every experience (uploaded by APMOfficial and
-- DistrokidOfficial). Titles and artists are the Creator Store's, for
-- whoever wants to audition or swap them.

export type Track = { id: number, title: string, artist: string, seconds: number }

local Playlist = {}

Playlist.TRACKS = {
	{ id = 126286610129774, title = "Elven Retreat", artist = "QTB RaDiO", seconds = 94 },
	{ id = 70835587306804, title = "Rain on the Thatch", artist = "QTB RaDiO", seconds = 150 },
	{ id = 99649863026699, title = "Wizard's Tome", artist = "QTB RaDiO", seconds = 105 },
	{ id = 115370495675203, title = "Oracle's Brew", artist = "QTB RaDiO", seconds = 140 },
	{
		id = 96350647769450,
		title = "Twilight in the Quiet Vale",
		artist = "JoJo Melodies",
		seconds = 127,
	},
	{ id = 92717652056437, title = "The Baker's Candle", artist = "JoJo Melodies", seconds = 156 },
	{ id = 121655004195658, title = "Peaceful Kingdom", artist = "JoJo Melodies", seconds = 169 },
	{
		id = 99458479340541,
		title = "Leaves on the Old Bridge",
		artist = "JoJo Melodies",
		seconds = 175,
	},
	{ id = 78119946340661, title = "Tranquil Fire Glow", artist = "Cat arch music", seconds = 202 },
	{
		id = 131312553726777,
		title = "Cave Ember Lullaby",
		artist = "Cat arch music",
		seconds = 198,
	},
	{ id = 9038197447, title = "Peaceful Meadow", artist = "Bruton TV Series", seconds = 127 },
	{ id = 1842181663, title = "Tender Reflection", artist = "KPM - FTV Media", seconds = 252 },
	{ id = 1845215646, title = "Gentle Mist", artist = "Sean Elder", seconds = 102 },
	{ id = 1843457023, title = "Magic Forest", artist = "Evelyne Datl", seconds = 150 },
} :: { Track }

Playlist.VOLUME = 0.22 -- the music's whole volume, well under the hits
Playlist.FADE = 3 -- seconds each track fades in, and out at its end
Playlist.GAP = 4 -- seconds of quiet between tracks
Playlist.START_DELAY = 4 -- seconds after joining before the first track

-- A shuffled order of every track (indices into TRACKS). It never starts
-- with `last`, so no track plays twice in a row when the list runs out and
-- is shuffled again. `random(n)` returns a whole number from 1 to n.
function Playlist.shuffle(count: number, last: number?, random: (n: number) -> number): { number }
	local order = table.create(count)
	for i = 1, count do
		order[i] = i
	end
	for i = count, 2, -1 do
		local j = random(i)
		order[i], order[j] = order[j], order[i]
	end
	if count > 1 and order[1] == last then
		local j = 1 + random(count - 1)
		order[1], order[j] = order[j], order[1]
	end
	return order
end

return Playlist
