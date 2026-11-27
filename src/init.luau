const Types = require(script.Types)

export type LuaTNode = Types.LuaTNode
export type LuaTEntry = Types.LuaTEntry

export const encode = require(script.Encode).luaT_encode
export const decode = require(script.Decode).luaT_decode