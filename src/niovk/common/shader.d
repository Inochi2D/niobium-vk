/**
    NioVK Vulkan Shaders
    
    Copyright:
        Copyright © 2025, Kitsunebi Games
        Copyright © 2025, Inochi2D Project
    
    License:    $(LINK2 http://www.boost.org/LICENSE_1_0.txt, Boost License 1.0)
    Authors:
        Luna Nielsen
*/
module niovk.common.shader;
import niobium.compiler;
import niobium.result;
import niobium.shader;
import niobium.types;
import niovk.common;
import vulkan.core;
import numem;
import nulib;

/**
    A shader library.
*/
class NvkLibrary : NioLibrary {
private:
@nogc:
    NioCompiledLibrary library_;

    void onLabelSet(string label) { }
public:
    mixin DeviceObjectImpl!();

    /// Destructor
    ~this() {
        library_.release();
    }

    /**
        Constructs a new shader library.
    */
    this(NvkDevice device, NioCompiledLibrary library) {
        this.device_ = device;
        this.library_ = library;
    }

    /**
        Attempts to create a new shader library from the given data.

        Params:
            buffer = The buffer to create the library from.

        Returns:
            A new $(D NvkLibrary) on success,
            $(D null) on failure.
    */
    static NvkLibrary tryCreateLibrary(NvkDevice device, ubyte[] buffer) {
        NioCompiledLibrary library;
        if (nio_niolib_read(buffer, library) == NIO_SUCCESS) {
            return nogc_trynew!NvkLibrary(device, library);
        }
        return null;
    }

    /**
        Creates a new shader constants object.
    */
    override NioShaderConstants createConstants() {
        return nogc_trynew!NvkShaderConstants();
    }

    /**
        Creates a new optionally specialized shader function.

        Params:
            name =      The name of the entrypoint for the function.
            consts =    Optionally provided shader constants.

        Returns:
            A new $(D NioShaderFunction) on success,
            $(D null) on failure.
    */
    override 
    NioShaderFunction createFunction(string name, NioShaderConstants consts = null) {
        NioCompiledFunction fn;
        if (library_.getFunction(name, fn) == NIO_SUCCESS) {
            return nogc_trynew!NvkShaderFunction(device, fn, cast(NvkShaderConstants)consts);
        }
        return null;
    }
}

/**
    Shader constants associated with a shader.
*/
class NvkShaderConstants : NioShaderConstants {
private:
@nogc:
    vector!VkSpecializationMapEntry entries_;
    NioShaderValue[]                data_;

    /**
        Finds a shader constant entry.
    */
    ptrdiff_t findEntry(int index) {
        foreach(i, entry; entries_) {
            if (entry.constantID == index)
                return i;
        }
        return -1;
    }

public:
    mixin RefCountedImpl!();

    /// Destructor
    ~this() {
        entries_.clear();
    }
    
    /**
        Sets the given shader constant by its index.

        Params:
            index = The index of the constant.
            value = The new value of the constant.

        Returns:
            $(D NIO_SUCCESS) if the constant was set,
            $(D NIO_ERROR_OUT_OF_RANGE) if the given index does not exist,
            $(D NIO_ERROR_INVALID_ARGUMENT) if the value provided is of
            the wrong type.
    */
    override NioResult set(int index, NioShaderValue value) {
        ptrdiff_t idx = findEntry(index);
        if (idx == -1) {
            idx = entries_.length;
            entries_ ~= VkSpecializationMapEntry();
            data_ = data_.nu_resize(data_.length+1);
        }

        entries_[idx] = VkSpecializationMapEntry(
            constantID: index,
            offset: cast(uint)(data_.length*NioShaderValue.sizeof),
            size: value.type.sizeOf()
        );
        data_[idx] = value;
        return NIO_SUCCESS;
    }
    
    /**
        Gets the given shader constant by its index.

        Params:
            index = The index of the constant.
            value = The place to store the value.

        Returns:
            $(D NIO_SUCCESS) if the constant was fetched,
            $(D NIO_ERROR_OUT_OF_RANGE) if the given index does not exist.
    */
    override NioResult get(int index, ref NioShaderValue value) {
        ptrdiff_t idx = findEntry(index);
        if (idx >= 0) {
            value = data_[idx];
            return NIO_SUCCESS;
        }
        return NIO_ERROR_OUT_OF_RANGE;
    }

    /**
        Gets the Vulkan specialization info defined by this
        shader constant list.
    */
    final VkSpecializationInfo toSpecializationInfo() {
        return VkSpecializationInfo(
            mapEntryCount: cast(uint)entries_.length,
            pMapEntries: entries_.ptr,
            dataSize: data_.length*NioShaderValue.sizeof,
            pData: cast(void*)data_.ptr
        );
    }
}

/**
    A shader function.
*/
class NvkShaderFunction : NioShaderFunction {
private:
@nogc:
    NvkShaderConstants constants_;
    VkShaderModule handle_;
    nstring entrypoint_;

    /// Performs setup of the shader function.
    void setup(NvkDevice device, NioCompiledFunction func, NvkShaderConstants constants) {
        auto createInfo = VkShaderModuleCreateInfo(
            codeSize: cast(uint)func.words.length,
            pCode: func.words.ptr,
        );
        vkCreateShaderModule(device.handle, &createInfo, null, handle_);
    }

    void onLabelSet(string label) { }

public:
    mixin DeviceObjectImpl!();

    /**
        The handle of the function.
    */
    final @property VkShaderModule handle() => handle_;

    /**
        Specialization constants.
    */
    final @property NvkShaderConstants constants() => constants_;

    /**
        The entrypoint of the function.
    */
    override @property string name() => entrypoint_[];

    /**
        Vertex attributes of the function, if present.
    */
    override @property NioVertexAttribute[] attributes() => null;

    /// Destructor
    ~this() {
        if (constants_)
            constants_.release();

        entrypoint_.clear();
        vkDestroyShaderModule(device.handle, handle_, null);
        handle_ = null;
    }

    /**
        Constructs a new shader function.

        Params:
            device =    The device
            func =      The compiled function to read SPIR-V from.
            constants = Optional specialization constants.
    */
    this(NvkDevice device, NioCompiledFunction func, NvkShaderConstants constants) {
        this.device_ = device;
        this.entrypoint_ = func.entrypoint;
        if (constants)
            this.constants_ = constants.retain();

        this.setup(device, func, constants);
    }
}