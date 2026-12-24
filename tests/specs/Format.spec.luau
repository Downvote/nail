-- AUTO's caption keeps its number: it drops "up to", then shortens the
-- number, rather than run past the room it has (a phone's AUTO button cut
-- "up to 1 in 2,500" down to "up to 1 in").
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Format = T.requireSrc("shared/Logic/Format")

	describe("Format.reachCaption", function()
		it("says it in full where there's room", function()
			expect(Format.reachCaption(2500, 40)).toBe("up to 1 in 2,500")
			expect(Format.reachCaption(14, 13)).toBe("up to 1 in 14")
		end)

		it("drops 'up to' before it loses the number", function()
			expect(Format.reachCaption(2500, 13)).toBe("1 in 2,500")
			expect(Format.reachCaption(250000, 13)).toBe("1 in 250,000")
		end)

		it("shortens a long number last", function()
			expect(Format.reachCaption(12000000, 13)).toBe("1 in 12M")
			expect(Format.reachCaption(400000000, 13)).toBe("1 in 400M")
		end)

		it("says so when AUTO takes everything", function()
			expect(Format.reachCaption(math.huge, 40, math.huge)).toBe("every material")
			expect(Format.reachCaption(math.huge, 13, math.huge)).toBe("everything")
		end)

		it("fits a phone's 13 characters at every reach", function()
			local reach = 2
			while reach < 1e9 do
				local caption = Format.reachCaption(reach, 13)
				expect(#caption <= 13).toBe(true)
				expect(string.find(caption, "1 in ", 1, true) ~= nil).toBe(true)
				reach = math.floor(reach * 1.37) + 1
			end
		end)
	end)
end
