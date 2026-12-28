/**
    NioVK Vulkan Buffers
    
    Copyright:
        Copyright © 2026, Kitsunebi Games
        Copyright © 2026, Inochi2D Project
    
    License:    $(LINK2 http://www.boost.org/LICENSE_1_0.txt, Boost License 1.0)
    Authors:
        Luna Nielsen
*/
module niovk.common.buffer;
import niovk.common.heap.allocator;
import niovk.common.heap.memory;
import niovk.common;
import niobium.resource;
import niobium.buffer;
import vulkan.core;
import numem;

public import niobium.buffer;
public import niobium.vertexformat;

/**
    Vulkan Buffer
*/
class NvkBuffer : NioBuffer {
private:
@nogc:
    NioBufferDescriptor desc_;
    VkBuffer            handle_;
    NvkAllocator        allocator_;
    NvkAllocation       allocation_;

    void onLabelSet(string label) {
        this.setDebugName(VK_OBJECT_TYPE_BUFFER, handle_, label);
    }

public:

    /// Implements NioDeviceObject and RefCounted.
    mixin DeviceObjectImpl!();

    /**
        Underlying Vulkan handle.
    */
    override @property void* handle() => cast(void*)handle_;

    /**
        Storage mode of the resource.
    */
    override @property NioStorageMode storageMode() => desc_.storage;

    /**
        Size of the resource in bytes.
    */
    override @property uint size() => cast(uint)allocation_.size;

    /**
        The usage flags of the buffer.
    */
    override @property NioBufferUsage usage() => desc_.usage;

    /// Destructor
    ~this() {
        if (allocation_.memory) {
            allocator_.free(allocation_);
            allocation_ = NvkAllocation.init;
        }
        
        vkDestroyBuffer(device.handle, handle_, null);
        handle_ = null;
        allocator_ = null;
    }

    /**
        Constructs a new $(D NvkBuffer).

        Params:
            device =    The device to create the buffer on.
            info =      The allocated buffer instance.
    */
    this(NvkDevice device, VkAllocatedBufferInfo info) {
        this.device_ = device;
        this.desc_ = info.desc;
        this.handle_ = info.handle;
        this.allocator_ = info.allocator;
        this.allocation_ = info.allocation;
    }

    /**
        Attempts to create a Vulkan buffer with the given descriptor.
    */
    static NvkBuffer tryCreateBuffer(NvkDevice device, NioBufferDescriptor desc, 
                                     NvkAllocator allocator) {
        auto result = .tryCreateBuffer(device.handle, desc, 
            allocator ? allocator : device.allocator
        );
        if (result.handle) {
            return nogc_trynew!NvkBuffer(device, result);
        }
        return null;
    }
    
    /**
        Maps the buffer, increasing the internal mapping
        reference count.

        Returns:
            The mapped buffer or $(D null) on failure.
    */
    override void[] map() {
        if (!allocation_.memory || !allocation_.memory.isMappable)
            return null;

        return allocation_.memory.map(allocation_.offset, allocation_.size);
    }

    
    /**
        Unmaps the buffer, decreasing the internal mapping
        reference count.
    */
    override void unmap() {
        if (!allocation_.memory)
            return;
        
        if (!allocation_.memory.isCoherent)
            allocation_.memory.flush();

        if (allocation_.memory.isMappable)
            allocation_.memory.unmap();
    }

    /**
        Uploads data to the buffer.
        
        Note:
            Depending on the implementation this may be done during 
            the next frame in an internal staging buffer.

        Params:
            data =      The data to upload.
            offset =    Offset into the buffer to upload the data.
    */
    override NioBuffer upload(void[] data, size_t offset) {
        import nulib.math : min;

        if (allocation_.memory && allocation_.memory.isMappable) {
            if (void[] mapped = this.map()) {
                size_t start = min(offset, mapped.length);
                size_t end = min(offset+data.length, mapped.length);
                size_t srcEnd = min(data.length, end-start);
                
                mapped[start..end] = data[0..srcEnd];

                this.unmap();
            }
        } else {
            device.uploadDataToBuffer(this, offset, data);
        }
        return this;
    }

    /**
        Downloads data from a buffer.
        
        Params:
            offset =    Offset into the buffer to download from.
            length =    Length of data to download, in bytes.
        
        Returns:
            A nogc slice of data on success,
            $(D null) otherwise.
    */
    override void[] download(size_t offset, size_t length) {
        import nulib.math : min;
        
        if (allocation_.memory && allocation_.memory.isMappable) {
            if (void[] mapped = this.map()) {
                size_t start = min(offset, mapped.length);
                size_t end = min(offset+length, mapped.length);

                auto result = mapped[start..end].nu_dup();
                this.unmap();
                return result;
            }
        } else {
            return device.downloadDataFromBuffer(this, offset, length);
        }
        return null;
    }
}

/**
    An allocated buffer with backing memory.
*/
struct VkAllocatedBufferInfo {
public:
@nogc:

    /**
        The descriptor used to create the buffer.
    */
    NioBufferDescriptor desc;

    /**
        The Vulkan Buffer.
    */
    VkBuffer        handle;

    /**
        The allocator which created the buffer.
    */
    NvkAllocator    allocator;

    /**
        The memory allocation.
    */
    NvkAllocation   allocation;
}

/**
    Attempts to create a Vulkan buffer and memory allocation from
    the given descriptor.
*/
VkAllocatedBufferInfo tryCreateBuffer(VkDevice device, NioBufferDescriptor desc, NvkAllocator allocator) @nogc {
    VkAllocatedBufferInfo result = {
        desc: desc,
        allocator: allocator,
    };

    // Invalid usage.
    if (desc.usage == NioBufferUsage.none)
        return VkAllocatedBufferInfo.init; 

    // Attempt to create the logical buffer object.
    auto createInfo = VkBufferCreateInfo(
        size: desc.size,
        usage: desc.usage.toVkBufferUsage(),
        sharingMode: VK_SHARING_MODE_EXCLUSIVE
    );
    if (vkCreateBuffer(device, &createInfo, null, result.handle) != VK_SUCCESS)
        return VkAllocatedBufferInfo.init;

    // Attempt to allocate the required memory for the buffer.
    VkMemoryRequirements memRequirements;
    vkGetBufferMemoryRequirements(device, result.handle, &memRequirements);

    VkMemoryAllocateFlags flags = desc.storage.toVkMemoryProperties();
    ptrdiff_t type = allocator.getTypeForMasked(flags, memRequirements.memoryTypeBits);
    if (type >= 0) {
        result.allocation = allocator.malloc(memRequirements.size, cast(uint)type);
        if (result.allocation.memory) {

            // If succeeded, bind the memory to the buffer,
            // and return the VkAllocatedBufferInfo.
            vkBindBufferMemory(
                device, 
                result.handle, 
                result.allocation.memory.handle,
                result.allocation.offset 
            );
            return result;
        }
    }

    // The operation failed.
    vkDestroyBuffer(device, result.handle, null);
    return VkAllocatedBufferInfo.init;
}

/**
    Converts a $(D NioIndexType) type to its $(D VkIndexType) equivalent.

    Params:
        value = The $(D NioIndexType)
    
    Returns:
        The $(D VkIndexType) equivalent.
*/
pragma(inline, true)
VkIndexType toVkIndexType(NioIndexType value) @nogc {
    final switch(value) with(NioIndexType) {
        case u16:  return VK_INDEX_TYPE_UINT16;
        case u32:  return VK_INDEX_TYPE_UINT32;
    }
}

/**
    Converts a $(D NioBufferUsage) bitmask to its $(D VkBufferUsageFlags) equivalent.

    Params:
        usage = The $(D NioBufferUsage)
    
    Returns:
        The $(D VkBufferUsageFlags) equivalent.
*/
pragma(inline, true)
VkBufferUsageFlags toVkBufferUsage(NioBufferUsage usage) @nogc {
    VkBufferUsageFlags result = 0;
    if (usage & NioBufferUsage.transfer)
        result |= VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT;
        
    if (usage & NioBufferUsage.uniformBuffer)
        result |= VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT;

    if (usage & NioBufferUsage.storageBuffer)
        result |= VK_BUFFER_USAGE_STORAGE_BUFFER_BIT;

    if (usage & NioBufferUsage.indexBuffer)
        result |= VK_BUFFER_USAGE_INDEX_BUFFER_BIT;

    if (usage & NioBufferUsage.vertexBuffer)
        result |= VK_BUFFER_USAGE_VERTEX_BUFFER_BIT;

    if (usage & NioBufferUsage.videoDecode)
        result |= VK_BUFFER_USAGE_VIDEO_DECODE_SRC_BIT_KHR | VK_BUFFER_USAGE_VIDEO_DECODE_DST_BIT_KHR;

    if (usage & NioBufferUsage.videoEncode)
        result |= VK_BUFFER_USAGE_VIDEO_ENCODE_SRC_BIT_KHR | VK_BUFFER_USAGE_VIDEO_ENCODE_DST_BIT_KHR;

    return result;
}