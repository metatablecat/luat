export type LuaTEntry = number | boolean | string | vector | buffer | LuaTNode
export type LuaTNode = {
	[LuaTEntry]: LuaTEntry
}

export const TYPESMODULE = nil