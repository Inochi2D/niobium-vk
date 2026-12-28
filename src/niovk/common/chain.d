/**
    NioVK Struct Chain managment.
    
    Copyright:
        Copyright © 2025, Kitsunebi Games
        Copyright © 2025, Inochi2D Project
    
    License:    $(LINK2 http://www.boost.org/LICENSE_1_0.txt, Boost License 1.0)
    Authors:
        Luna Nielsen
*/
module niovk.common.chain;

/**
    A template which creates a chainable struct.

    This will create a new struct type where each element is one of
    the given types.

    The name of each member will be the name of the chain type, with the prefix removed,
    turned into camel case.

    $(P
        For example, the following instantiation:  
        $(D ChainStructT!("VkPhysicalDevice", VkPhysicalDeviceProperties2, VkPhysicalDeviceVulkan11Properties))
    )

    Will create a struct with the following layout:  
    ```d
    struct ChainStructT {
        VkPhysicalDeviceProperties2 properties2;
        VkPhysicalDeviceVulkan11Properties vulkan11Properties;

        alias properties2 this;
    } 
    ```
*/
template ChainStructT(string prefix, FT...) {
    import nulib.text.ascii : toLower;

    // Imported all used modules
    static foreach(T; FT) {
        mixin("import ", __traits(fullyQualifiedName, __traits(parent, T)), ";");
    }

    // Ensure the prefixes for all of the chained elements are
    // correct.
    static foreach(T; FT) {
        static assert(hasPrefix!(__traits(identifier, T), prefix), "Unexpected type " ~ __traits(identifier, T) ~ "!");
        static assert(is(typeof(T.sType)) && is(typeof(T.pNext)), T.stringof~" is not a vulkan chained struct!");
    }

    // The item name; essentially the name with the prefix lobbed off,
    // turned into camelCase.
    enum itemName(T) = (() {
        enum typeName = __traits(identifier, T);
        return toLower(typeName[prefix.length]) ~ typeName[prefix.length+1..$];
    })();

    // The actual chained struct.
    static struct ChainStructT {
    public:
    @nogc:
        static foreach(T; FT) {
            mixin(T.stringof, " ", itemName!T, ";");
        }

        mixin("alias ", itemName!(FT[0]), " this;");

        /**
            Clears the chain.
        */
        ref typeof(this) clear() nothrow pure {
            static foreach(i; 0..cast(ptrdiff_t)this.tupleof.length-1) {
                this.tupleof[i].pNext = &this.tupleof[i+1];
            }
            return this;
        }
    }
}

template hasPrefix(string name, string prefix) {
    enum hasPrefix = name.length >= prefix.length &&
                     name[0..prefix.length] == prefix;
}

template hasPostfix(string name, string postfix) {
    enum hasPostfix = name.length >= prefix.length &&
                      name[$-prefix.length..$] == prefix;
}