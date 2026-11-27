const Types = require("@self/Types")

export type LuaTNode = Types.LuaTNode
export type LuaTEntry = Types.LuaTEntry

export const encode = require("@self/Encode").luaT_encode
export const decode = require("@self/Decode").luaT_decode