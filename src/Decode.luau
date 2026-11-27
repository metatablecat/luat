--!strict
const Types = require("@self/../Types")
const Base64 = require("@self/../Base64")

type Lexer = {
	buffer: buffer,
	offset: number,
	size: number
}

const function peekAny(lexer: Lexer, lookahead: number?): number
	lookahead = lookahead or 0
	return if lexer.offset + lookahead < lexer.size then buffer.readu8(lexer.buffer, lexer.offset + lookahead) else 0
end

const function isWhitespace(ch: number): boolean
	return (ch >= 9 and ch <= 13) or ch == 32
end

const function isAlpha(ch: number): boolean
	return (ch >= 65 and ch <= 90) or (ch >= 97 and ch <= 122)
end

const function isDigit(ch: number): boolean
	return (ch >= 48 and ch <= 57)
end

const function skipLongSeperator(lexer: Lexer, start: number): number
	lexer.offset += 1
	local count = 0
	while peekAny(lexer) == 61 do
		lexer.offset += 1
		count+=1
	end

	return if start == peekAny(lexer) then count else (-count-1)
end

const function readLongString(lexer: Lexer, sep: number, isComment: boolean): string?
	lexer.offset += 1
	local startOffset = lexer.offset

	local ch = peekAny(lexer)
	while ch ~= 0 do
		if ch == 93 then
			if skipLongSeperator(lexer, 93) == sep then
				lexer.offset += 1
				if isComment then return nil end

				const endOffset = lexer.offset - sep - 2
				return buffer.readstring(lexer.buffer, startOffset, endOffset - startOffset)
			end
		else
			lexer.offset += 1
		end
		ch = peekAny(lexer)
	end

	error("broken long string or comment")
end

const function skipComment(lexer: Lexer)
	lexer.offset += 1
	local ch = peekAny(lexer)
	if peekAny(lexer) == 91 then
		-- long comment
		const sep = skipLongSeperator(lexer, 91)
		if sep >= 0 then
			readLongString(lexer, sep, false)
		end
	end

	while ch ~= 0 and ch ~= 13 and ch ~= 10 do
		lexer.offset += 1
		ch = peekAny(lexer)
	end
end

const function skipWhitespace(lexer: Lexer)
	while true do
		const ch = peekAny(lexer)
		if ch == 0 then
			return 0
		elseif ch == 45 then
			if peekAny(lexer, 1) == 45 then
				skipComment(lexer)
			end
		elseif not isWhitespace(ch) then
			return ch
		end
		lexer.offset += 1
	end
end

const function peekch(lexer: Lexer)
	const ch = skipWhitespace(lexer)
	if ch == 0 then error("reached EOF unexpectedly") end
	return ch
end

const function parseNumber(lexer: Lexer): number
	local base = 10
	local sign = 1

	local ch = peekch(lexer)
	if ch == 45 then
		sign = -1
		lexer.offset += 1
		ch = peekch(lexer)
	end

	-- look for base specifier as it may be present
	-- b = 2, x = 16
	if ch == 48 then
		local baselookahead = peekAny(lexer, 1)
		if baselookahead == 66 or baselookahead == 98 then
			base = 2
			lexer.offset += 2
		elseif baselookahead == 88 or baselookahead == 120 then
			base = 16
			lexer.offset += 2
		end
		-- scanning for inf or nan
	elseif ch == 73 or ch == 105 then
		const la1, la2 = peekAny(lexer, 1), peekAny(lexer, 2)
		if (la1 == 78 or la1 == 110) and (la2 == 70 or la2 == 102) then
			lexer.offset += 3
			return sign * math.huge
		end
	elseif ch == 78 or ch == 110 then
		const la1, la2 = peekAny(lexer, 1), peekAny(lexer, 2)
		if (la1 == 65 or la1 == 97) and (la2 == 78 or la2 == 110) then
			lexer.offset += 3
			return math.nan
		end
	end

	-- now we can start scanning the number
	-- this works by checking this list of valid objects 0,1,2,3,4,5,6,7,8,9,.,e,E,+
	local start = lexer.offset
	while isDigit(ch) or ch == 43 or ch == 45 or ch == 46 or ch == 69 or ch == 95 or ch == 101 do
		lexer.offset += 1
		ch = peekAny(lexer)
	end
	const num = tonumber(buffer.readstring(lexer.buffer, start, lexer.offset - start), base)
	if not num then error("malformed number") end
	return num
end

const function readName(lexer: Lexer): string
	const startOffset = lexer.offset
	local ch = peekAny(lexer)
	if not (isAlpha(ch) or ch == 95) then
		error("invalid identifier")
	end
	lexer.offset += 1
	ch = peekAny(lexer)
	while isAlpha(ch) or isDigit(ch) or ch == 95 do
		lexer.offset += 1
		ch = peekAny(lexer)
	end
	return buffer.readstring(lexer.buffer, startOffset, lexer.offset - startOffset)
end

const function parseVector(lexer: Lexer)
	if peekch(lexer) ~= 40 then error("expected open parenthesis") end
	lexer.offset += 1
	const x = parseNumber(lexer)
	if peekch(lexer) ~= 44 then error("execpted comma") end
	lexer.offset += 1
	const y = parseNumber(lexer)
	if peekch(lexer) ~= 44 then error("execpted comma") end
	lexer.offset += 1
	const z = parseNumber(lexer)
	if peekch(lexer) ~= 41 then error("execpted closed parenthesis") end
	lexer.offset += 1

	return vector.create(x,y,z)
end

const function getExactStringSize(lexer: Lexer, delim: number): (number, number)
	const start = lexer.offset
	while true do
		const ch = peekAny(lexer)
		if ch == 0 or ch == 10 then
			error("unterminated string")
		elseif ch == delim then
			const size = lexer.offset - start
			lexer.offset += 1
			return start, size
		else
			lexer.offset += 1
		end
	end
end

const function parseBufferLit(lexer: Lexer): buffer
	lexer.offset += 1
	local expectCloseParen = false
	if peekch(lexer) == 40 then
		expectCloseParen = true
		lexer.offset += 1
	end

	const delim = peekch(lexer)
	if not (delim == 34 or delim == 39) then error("expected string") end
	lexer.offset += 1
	const start, size = getExactStringSize(lexer, delim)

	const buf = buffer.create(size)
	buffer.copy(buf, 0, lexer.buffer, start, size)
	lexer.offset += size

	if expectCloseParen then
		if peekch(lexer) ~= 41 then error("expected close parenthesis") end
		lexer.offset += 1
	end

	return buf
end

const function parseBuffer64(lexer: Lexer)
	lexer.offset += 1
	local expectCloseParen = false
	if peekch(lexer) == 40 then
		expectCloseParen = true
		lexer.offset += 1
	end

	const delim = peekch(lexer)
	if not (delim == 34 or delim == 39) then error("expected string") end
	lexer.offset += 1
	const start, size = getExactStringSize(lexer, delim)
	const buf = Base64.decode(lexer.buffer, start, size)
	lexer.offset += size

	if expectCloseParen then
		if peekch(lexer) ~= 41 then error("expected close parenthesis") end
		lexer.offset += 1
	end

	return buf
end

const function parseIdentifierObject(lexer: Lexer): buffer | boolean | vector | number
	const name = readName(lexer)
	if name == "true" then
		return true
	elseif name == "false" then
		return false
	elseif string.lower(name) == "inf" then
		return math.huge
	elseif string.lower(name) == "nan" then
		return math.nan
	elseif name == "vector" then
		return parseVector(lexer)
	elseif name == "buffer" then
		return parseBufferLit(lexer)
	elseif name == "b64b" then
		return parseBuffer64(lexer)
	end

	error(`unknown function {name}`)
end

const function hexdecode(ch: number): number
	if (ch >= 65 and ch <= 70) then
		--ABCDEF
		return ch - 55
	elseif (ch >= 97 and ch <= 102) then
		--abcdef
		return ch - 87
	elseif isDigit(ch) then
		return ch - 48
	end

	return -1
end

const function utf8Error(lexer: Lexer)
	-- hex decode sequence
	local codepoint = 0
	if peekAny(lexer) ~= 123 then error("invalid hex escape") end
	lexer.offset += 1
	local ch = peekAny(lexer)
	codepoint = hexdecode(ch)
	if codepoint == -1 then error("invalid hex escape") end
	lexer.offset += 1

	while true do
		ch = peekAny(lexer)
		lexer.offset += 1
		
		if ch == 125 then break end
		
		const nextpoint = hexdecode(ch)
		if nextpoint == -1 then error("invalid hex escape") end
		codepoint = (codepoint * 16) + nextpoint
		
		if codepoint > 0x10FFFF then
			error("invalid hex escape")
		end
	end
	
	-- shortcut: we can just use utf8.char here
	return utf8.char(codepoint)
end

const function parseQuotedString(lexer: Lexer, quote: number)
	const worker = {}
	local windowStart = 0
	lexer.offset += 1

	while true do
		const ch = peekAny(lexer)
		if ch == 0 or ch == 10 then
			error("malformed string")
		elseif ch == quote then
			-- push final window into worker and break
			if windowStart > 0 then
				table.insert(worker, buffer.readstring(lexer.buffer, windowStart, lexer.offset - windowStart))
			end
			lexer.offset += 1
			break
		elseif ch == 92 then
			-- push existing buffer
			if windowStart > 0 then
				table.insert(worker, buffer.readstring(lexer.buffer, windowStart, lexer.offset - windowStart))
				windowStart = 0
			end
			lexer.offset += 1

			const specifier = peekAny(lexer)
			if specifier == 0 or ch == 10 then
				error("malformed string")
			end

			if isDigit(specifier) then -- \00 binary matching thingimajib
				const d0 = peekAny(lexer, 1)
				const d1 = peekAny(lexer, 2)

				local int = specifier - 48
				if isDigit(d0) then
					int = (int * 10) + (d0 - 48)
					if isDigit(d1) then
						int = (int * 10) + (d1 - 48)
						lexer.offset += 3
					else
						lexer.offset += 2
					end
				else
					lexer.offset += 1
				end

				if int < 0 or int > 255 then
					error("malformed string")
				end

				table.insert(worker, string.char(int))

				continue
			elseif specifier == 97 then -- \a
				table.insert(worker, "\a")
				lexer.offset += 1
				continue
			elseif specifier == 98 then -- \b
				table.insert(worker, "\b")
				lexer.offset += 1
				continue
			elseif specifier == 102 then -- \f
				table.insert(worker, "\f")
				lexer.offset += 1
				continue
			elseif specifier == 110 then -- \n
				table.insert(worker, "\n")
				lexer.offset += 1
				continue
			elseif specifier == 114 then -- \r
				table.insert(worker, "\r")
				lexer.offset += 1
				continue
			elseif specifier == 116 then -- \t
				table.insert(worker, "\t")
				lexer.offset += 1
				continue
			elseif specifier == 117 then --\u{}
				lexer.offset += 1
				table.insert(worker, utf8Error(lexer))
				continue
			elseif specifier == 118 then -- \v
				table.insert(worker, "\v")
				lexer.offset += 1
				continue
			elseif specifier == 120 then -- \x00
				lexer.offset += 1

				const h0 = hexdecode(peekAny(lexer))
				const h1 = hexdecode(peekAny(lexer, 1))
				if h0 == -1 or h1 == -1 then error("illegal hex sequence") end

				table.insert(worker, string.char(h0 * 16 + h1))
				lexer.offset += 2
				continue
			elseif specifier == 122 then --\z
				-- do nothing, luau doesn't read these
				lexer.offset += 1
				continue
			end
		end

		if windowStart == 0 then
			windowStart = lexer.offset
		end
		lexer.offset += 1
	end

	return table.concat(worker, "")
end

local decodeValue

const function parseTable(lexer: Lexer)
	lexer.offset += 1
	const tab: {[Types.LuaTIndexable]: Types.LuaTEntry} = {}
	local isEOT = false
	while true do
		const ch = peekch(lexer)
		if ch == 0 then
			error("unfinished table")
		elseif ch == 44 then
			error("invalid table")
		elseif ch == 125 then
			lexer.offset += 1
			return tab
		else
			if ch == 91 or isAlpha(ch) or ch == 95 then
				if isEOT then error("invalid table") end

				local index: Types.LuaTEntry
				if isAlpha(ch) or ch == 95 then
					index = readName(lexer)
				else
					lexer.offset += 1
					index = decodeValue(lexer)
					if peekch(lexer) ~= 93 then error("invalid table index") end
					lexer.offset += 1
				end
				
				if peekch(lexer) ~= 61 then error("invalid table index") end
				lexer.offset += 1
				tab[index] = decodeValue(lexer)
			else
				table.insert(tab::any, decodeValue(lexer))
			end

			if peekch(lexer) ~= 44 then
				isEOT = true
			else
				lexer.offset += 1
			end
		end
	end
end

function decodeValue(lexer: Lexer): Types.LuaTEntry
	const ch = peekch(lexer)
	if ch == 45 or ch == 46 or isDigit(ch) then
		return parseNumber(lexer)
	elseif ch == 91 then
		return readLongString(lexer, skipLongSeperator(lexer, 91), false)::string
	elseif ch == 34 or ch == 39 then
		return parseQuotedString(lexer, ch)
	elseif ch == 123 then
		return parseTable(lexer)
	else
		-- identifier object
		return parseIdentifierObject(lexer)
	end
end

export function luaT_decode(data: buffer | string): Types.LuaTEntry
	if type(data) == "string" then
		data = buffer.fromstring(data)
	end

	const lexer = {
		buffer = data::buffer,
		offset = 0,
		size = buffer.len(data::buffer)
	}

	const value = decodeValue(lexer)
	if skipWhitespace(lexer) ~= 0 then error("unexpected token near EOF") end
	return value
end