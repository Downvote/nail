--!strict
-- Minimal synchronous signal for module-to-module events.

export type Connection = {
	Disconnect: (self: Connection) -> (),
	Connected: boolean,
}

export type Signal<T...> = {
	Connect: (self: Signal<T...>, fn: (T...) -> ()) -> Connection,
	Fire: (self: Signal<T...>, T...) -> (),
}

local Signal = {}

function Signal.new<T...>(): Signal<T...>
	local handlers: { (T...) -> () } = {}

	local self = {}

	function self.Connect(_: any, fn: (T...) -> ()): Connection
		table.insert(handlers, fn)
		local connection = { Connected = true }
		function connection.Disconnect(conn: any)
			if not conn.Connected then
				return
			end
			conn.Connected = false
			local i = table.find(handlers, fn)
			if i then
				table.remove(handlers, i)
			end
		end
		return (connection :: any) :: Connection
	end

	function self.Fire(_: any, ...: T...)
		-- Copy so handlers may disconnect while firing.
		for _, fn in table.clone(handlers) do
			local ok, err = pcall(fn, ...)
			if not ok then
				warn(`[Signal] handler error: {err}`)
			end
		end
	end

	return (self :: any) :: Signal<T...>
end

return Signal
