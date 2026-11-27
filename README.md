# LuaT

Table serialization library for Luau tables.

# Usage

> This library requires the export syntax, which is currently requires the fast
> flag
>
> ```
> LuauExportValueSyntax
> ```

To encode a LuaT table, you can pass in any primitive into LuaT.encode()

```luau
print(buffer.tostring(LuaT.encode{
  foo = "bar",
  baz = true
})) --> {["foo"]=bar,["baz"]=true}
```

The encoder currently does not support pretty printing as the encoder is designed to be very fast.

Decoding works similarly using `LuaT.decode`, passing in a buffer or string will decode it into a Luau object if it is valid.

# Prior Art

* [dphfox's RFC](https://github.com/luau-lang/rfcs/pull/280) acts as a basis for this format, although a few deviations were made both for encoding speed and usability