-- Background music: every track is listed once with a real length, the
-- music stays quiet, and a shuffle plays every track once and never
-- repeats the track that just ended.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Playlist = T.requireSrc("shared/Playlist")

	local function seeded(seed: number)
		local state = seed
		return function(n: number): number
			state = (state * 1103515245 + 12345) % 2147483648
			return 1 + state % n
		end
	end

	describe("the tracks", function()
		it("are each listed once, a minute or longer", function()
			local seen = {}
			for _, track in Playlist.TRACKS do
				expect(seen[track.id] == nil).toBe(true)
				seen[track.id] = true
				expect(track.seconds >= 60).toBe(true)
				expect(#track.title > 0 and #track.artist > 0).toBe(true)
			end
			expect(#Playlist.TRACKS >= 10).toBe(true)
		end)

		it("play quietly, with fades shorter than any track", function()
			expect(Playlist.VOLUME > 0 and Playlist.VOLUME <= 0.35).toBe(true)
			for _, track in Playlist.TRACKS do
				expect(Playlist.FADE * 2 < track.seconds).toBe(true)
			end
		end)
	end)

	describe("shuffle", function()
		it("plays every track once", function()
			for seed = 1, 50 do
				local order = Playlist.shuffle(#Playlist.TRACKS, nil, seeded(seed))
				expect(#order).toBe(#Playlist.TRACKS)
				local seen = {}
				for _, index in order do
					expect(index >= 1 and index <= #Playlist.TRACKS).toBe(true)
					expect(seen[index] == nil).toBe(true)
					seen[index] = true
				end
			end
		end)

		it("never starts with the track that just ended", function()
			local random = seeded(7)
			local last: number? = nil
			for _ = 1, 200 do
				local order = Playlist.shuffle(#Playlist.TRACKS, last, random)
				expect(order[1] ~= last).toBe(true)
				last = order[#order]
			end
		end)

		it("does not always start the same way", function()
			local firsts = {}
			for seed = 1, 40 do
				firsts[Playlist.shuffle(#Playlist.TRACKS, nil, seeded(seed))[1]] = true
			end
			local count = 0
			for _ in firsts do
				count += 1
			end
			expect(count >= 5).toBe(true)
		end)
	end)
end
