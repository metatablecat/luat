--!optimize 2
--!native
--!strict
const MAX_GROWTH_SIZE = 2^30 -- 1GiB
const INITIAL_SIZE = 1024
const Base64 = require(script.Parent.Base64)
const Types = require(script.Parent.Types)

type DynBuffer = {
	buffer: buffer,
	size: number,
	offset: number
}

const TRUE = 1702195828
const FALS = 1936482662
const IDENTIFIER_RIGHT = 15709
const BACKSLASH = 92
const CONTROL_A = BACKSLASH + bit32.lshift(string.byte("a"), 8)
const CONTROL_B = BACKSLASH + bit32.lshift(string.byte("b"), 8)
const CONTROL_T = BACKSLASH + bit32.lshift(string.byte("t"), 8)
const CONTROL_N = BACKSLASH + bit32.lshift(string.byte("n"), 8)
const CONTROL_V = BACKSLASH + bit32.lshift(string.byte("v"), 8)
const CONTROL_F = BACKSLASH + bit32.lshift(string.byte("f"), 8)
const CONTROL_R = BACKSLASH + bit32.lshift(string.byte("r"), 8)
const ESCAPEQUOTE = BACKSLASH + bit32.lshift(string.byte('"'), 8)
const ESCAPESLASH = BACKSLASH + bit32.lshift(string.byte("\\"), 8)

const function DynBuffer(): DynBuffer
	return {
		buffer = buffer.create(INITIAL_SIZE),
		size =  INITIAL_SIZE,
		offset = 0
	}
end

const function grow(db: DynBuffer, requested: number)
	-- FIX: strings may blow up the growth size
	local newsize = db.size * 2
	while newsize < db.offset + requested do
		newsize *= 2
	end
	if newsize > MAX_GROWTH_SIZE then
		error("buffer too large")
	end

	const grown = buffer.create(newsize)
	buffer.copy(grown, 0, db.buffer)
	db.buffer = grown
	db.size = newsize
end

const function shrink(db: DynBuffer): buffer
	const out = buffer.create(db.offset)
	buffer.copy(out, 0, db.buffer, 0, db.offset)
	return out
end

const function hasSpace(db: DynBuffer, space: number): boolean
	return db.size - db.offset >= space
end

const function writeu8(db: DynBuffer, byte: number)
	if not hasSpace(db, 1) then grow(db, 1) end
	buffer.writeu8(db.buffer, db.offset, byte)
	db.offset += 1
end

const function writeu16(db: DynBuffer, bytes: number)
	if not hasSpace(db, 2) then grow(db, 2) end
	buffer.writeu16(db.buffer, db.offset, bytes)
	db.offset += 2
end

const function writeu32(db: DynBuffer, bytes: number)
	if not hasSpace(db, 4) then grow(db, 4) end
	buffer.writeu32(db.buffer, db.offset, bytes)
	db.offset += 4
end

const function writestring(db: DynBuffer, str: string)
	const strlen = string.len(str)
	if not hasSpace(db, strlen) then grow(db, strlen) end
	buffer.writestring(db.buffer, db.offset, str)
	db.offset += strlen
end

const function encodeBuffer(db: DynBuffer, src: buffer)
	const len = Base64.encodeLen(src)
	if not hasSpace(db, len + 8) then grow(db, len + 8) end
	buffer.writestring(db.buffer, db.offset, "b64b(\"")
	Base64.encode(src, db.buffer, db.offset + 6)
	buffer.writeu16(db.buffer, db.offset + 6 + len, 10530)
	db.offset += len + 8
end


const function encodeNumber(db: DynBuffer, num: number)
	writestring(db, tostring(num))
end

local encodeValue
const function encodeTable(dst: DynBuffer, tab: Types.LuaTNode)
	writeu8(dst, 123)
	local wroteData = false
	local lastIndex = 1
	for k, v in tab do
		-- [ index ] = value
		if lastIndex == k then
			lastIndex += 1
		else
			writeu8(dst, 91)
			encodeValue(dst, k)
			writeu16(dst, IDENTIFIER_RIGHT)
		end
		encodeValue(dst, v)
		wroteData = true
		writeu8(dst, 44)
	end
	if wroteData then dst.offset -= 1 end
	writeu8(dst, 125)
end

const function encodeUTF8String(dst: DynBuffer, val: string)
	local strlen = string.len(val)
	local offset = 0
	
	local windowStartPoint = 0
	local windowSize = 0

	writeu8(dst, 34)
	while offset < strlen do
		const ch = string.byte(val, offset + 1)

		if ch < 128 then
			if ch < 32 then
				-- push in any window bytes if any were allocated
				if windowSize > 0 then
					writestring(dst, string.sub(val, windowStartPoint + 1, windowStartPoint + windowSize))
					windowStartPoint = 0
					windowSize = 0
				end
				
				if ch == 7 then
					writeu16(dst, CONTROL_A)
				elseif ch == 8 then
					writeu16(dst, CONTROL_B)
				elseif ch == 9 then
					writeu16(dst, CONTROL_T)
				elseif ch == 10 then
					writeu16(dst, CONTROL_N)
				elseif ch == 11 then
					writeu16(dst, CONTROL_V)
				elseif ch == 12 then
					writeu16(dst, CONTROL_F)
				elseif ch == 13 then
					writeu16(dst, CONTROL_R)
				else
					writeu8(dst, BACKSLASH)
					writeu8(dst, 48 + (ch // 10))
					writeu8(dst, 48 + (ch % 10))
				end
			elseif ch == 34 then
				writeu16(dst, ESCAPEQUOTE)
			elseif ch == 92 then
				writeu16(dst, ESCAPESLASH)
			else
				if windowStartPoint == 0 then windowStartPoint = offset end
				windowSize += 1
			end
			offset += 1
		else
			-- validate utf8
			-- TODO: we can probably optimise this using a window approach where we copy a large chunk
			-- of data instead of one character at a time
			local writeSize = 0
			if ch < 224 then
				writeSize = 2
			elseif ch < 240 then
				writeSize = 3
			elseif ch < 248 then
				writeSize = 4
			else
				error("Invalid UTF-8 sequence")
			end

			if windowSize == 0 then windowStartPoint = offset end
			windowSize += writeSize
		end
	end
	
	if windowSize == strlen then
		-- fastpath: just copy the entire string in
		writestring(dst, val)
	elseif windowSize > 0 then
		-- push in any window bytes if any were allocated
		writestring(dst, string.sub(val, windowStartPoint + 1, windowStartPoint + windowSize))
	end
	
	writeu8(dst, 34)
end

function encodeValue(dst: DynBuffer, val: Types.LuaTEntry)
	if val == true then
		writeu32(dst, TRUE) -- true encoded as LE bytes
	elseif val == false then
		writeu32(dst, FALS)
		writeu8(dst, 101)
	elseif type(val) == "number" then
		encodeNumber(dst, val)
	elseif type(val) == "string" then
		encodeUTF8String(dst, val)
	elseif type(val) == "vector" then
		writestring(dst, "vector(")
		encodeNumber(dst, val.x)
		writeu8(dst, 44)
		encodeNumber(dst, val.y)
		writeu8(dst, 44)
		encodeNumber(dst, val.z)
		writeu8(dst, 41)
	elseif type(val) == "buffer" then
		encodeBuffer(dst, val)
	elseif type(val) == "table" then
		encodeTable(dst, val)
	else
		error(`cant encode value of type {typeof(val)} here`)
	end
end

export function luaT_encode(src: Types.LuaTEntry): buffer
	const db = DynBuffer()
	encodeValue(db, src)
	return shrink(db)
end