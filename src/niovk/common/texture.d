/**
    NioVK Vulkan Textures
    
    Copyright:
        Copyright © 2026, Kitsunebi Games
        Copyright © 2026, Inochi2D Project
    
    License:    $(LINK2 http://www.boost.org/LICENSE_1_0.txt, Boost License 1.0)
    Authors:
        Luna Nielsen
*/
module niovk.common.texture;
import niovk.common.heap.allocator;
import niovk.common.heap.memory;
import niovk.common.formats;
import niovk.common;
import niobium.resource;
import niobium.texture;
import vulkan.core;
import numem;

public import niobium.texture;
public import niobium.pixelformat;
public import niobium.types;

/**
    A texture with accompanying built-in view.
*/
class NvkTexture : NioTexture {
private:
@nogc:
    NioTextureDescriptor    desc_;
    NvkAllocator            allocator_;
    NvkAllocation           allocation_;
    VkImageLayout           layout_;
    bool                    isShared_;
    
    // Handles
    VkImage                 image_;
    VkImageView             view_;

    void onLabelSet(string label) {
        this.setDebugName(VK_OBJECT_TYPE_IMAGE, image_, label);
        this.setDebugName(VK_OBJECT_TYPE_IMAGE_VIEW, view_, label);
    }

public:

    /// Implements NioDeviceObject and RefCounted.
    mixin DeviceObjectImpl!();

    /**
        Underlying Vulkan Image View.
    */
    final @property VkImageView view() => view_;

    /**
        Underlying Vulkan Image Layout.
    */
    final @property VkImageLayout layout() => layout_;
    final @property void layout(VkImageLayout value) {
        layout_ = value;
    }

    /**
        The pixel format of the texture.
    */
    override @property NioPixelFormat format() => desc_.format;

    /**
        The type of the texture.
    */
    override @property NioTextureType type() => desc_.type;

    /**
        The usage flags of the texture.
    */
    override @property NioTextureUsage usage() => desc_.usage;

    /**
        Width of the texture in pixels.
    */
    override @property uint width() => desc_.width;

    /**
        Height of the texture in pixels.
    */
    override @property uint height() => desc_.height;

    /**
        Depth of the texture in pixels.
    */
    override @property uint depth() => desc_.depth;

    /**
        Array layer count of the texture.
    */
    override @property uint slices() => desc_.slices;

    /**
        Mip level count of the texture.
    */
    override @property uint levels() => desc_.levels;

    /**
        Whether the texture can be shared between process boundaries.
    */
    override @property bool isShareable() => isShared_;
    
    /// Destructor
    ~this() {
        if (allocation_.memory) {
            allocator_.free(allocation_);
            allocation_ = NvkAllocation.init;
        }
        allocator_ = null;
        
        vkDestroyImageView(device.handle, view_, null);
        this.view_ = null;

        vkDestroyImage(device.handle, image_, null);
        this.image_ = null;
    }

    /**
        Constructs a new texture.
    */
    this(NvkDevice device, VkImageInfo info) {
        this.device_ = device;
        this.desc_ = info.desc;
        this.image_ = info.image;
        this.view_ = info.view;
        this.layout_ = info.layout;
        this.allocator_ = info.allocator;
        this.allocation_ = info.allocation;
        this.isShared_ = info.isShared;
    }

    /**
        Attempts to create a texture view.

        Params:
            device =    The device that will own the texture.
            desc =      The descriptor for the texture.
            allocator = The allocator for the texture.

        Returns:
            A new $(D NvkTexture) on success,
            $(D null) on failure.
    */
    static NvkTextureView tryCreateView(NvkDevice device, VkImage image,
                                        NioTextureDescriptor desc) {
        auto createInfo = VkImageViewInfo(
            format: desc.format,
            type: desc.type,
            baseLevel: 0,
            levels: desc.levels,
            baseSlice: 0,
            slices: desc.slices
        );
        auto view = .tryCreateImageView(device.handle, image, createInfo);
        return view ? nogc_new!NvkTextureView(null, createInfo, view) : null;
    }

    /**
        Attempts to create a texture.

        Params:
            device =    The device that will own the texture.
            desc =      The descriptor for the texture.
            allocator = The allocator for the texture.

        Returns:
            A new $(D NvkTexture) on success,
            $(D null) on failure.
    */
    static NvkTexture tryCreateTexture(NvkDevice device, NioTextureDescriptor desc, 
                                       NvkAllocator allocator) {
        auto result = .tryCreateImage(device.handle, desc, 
            allocator ? allocator : device.allocator
        );
        if (result.image) {
            return nogc_trynew!NvkTexture(device, result);
        }
        return null;
    }

    /**
        Attempts to create a texture.

        Params:
            device =    The device that will own the texture.
            desc =      The descriptor for the texture.
            allocator = The allocator for the texture.

        Returns:
            A new $(D NvkTexture) on success,
            $(D null) on failure.
    */
    static NvkTexture tryCreateTextureShared(NvkDevice device, NioTextureDescriptor desc, 
                                             NvkAllocator allocator) {
        auto result = .tryCreateImageShared(device.handle, desc, 
            allocator ? allocator : device.allocator
        );
        
        if (result.image) {
            return nogc_trynew!NvkTexture(device, result);
        }
        return null;
    }

    /**
        Uploads data to the texture using a device-internal
        transfer queue.

        This is overall a slow operation, uploading via
        a $(D NioTransferCommandEncoder) is recommended.

        Params:
            region =    The region of the texture to upload to.
            level =     The mipmap level of the texture to upload to.
            slice =     The array slice of the texture to upload to, for non-array textures, set to 0.
            data =      The data to upload.
            rowStride = The stride of a single row of pixels.
    */
    override NioTexture upload(NioRegion3D region, uint level, uint slice, void[] data, uint rowStride) {
        device.uploadDataToTexture(this, region, level, slice, data, rowStride);
        return this;
    }

    /**
        Downloads data from a texture using a device-internal
        transfer queue.

        This is overall a slow operation, downloading via
        a $(D NioTransferCommandEncoder) is recommended.
        
        Params:
            region =    Region to download
            level =     Mip level to download
            slice =     Array slice to download
            rowStride = The stride of a single row of pixels.
        
        Returns:
            A nogc slice of data on success,
            $(D null) otherwise.
    */
    override void[] download(NioRegion3D region, uint level, uint slice, uint rowStride) {
        return device.downloadDataFromTexture(this, region, level, slice, rowStride);
    }

    /**
        Creates a new texture which reinterprets the data of this
        texture.

        Params:
            format =    Pixel format to interpret the texture as.
        
        Returns:
            A new $(D NioTexture) on success,
            $(D null) otherwise.
    */
    override NioTexture createView(NioPixelFormat format) {
        auto createInfo = VkImageViewInfo(
            format: format,
            type: desc_.type,
            baseLevel: 0,
            levels: desc_.levels,
            baseSlice: 0,
            slices: desc_.slices
        );

        auto view = .tryCreateImageView(device.handle, image_, createInfo);
        return view ? nogc_new!NvkTextureView(this, createInfo, view) : null;
    }

    /**
        Creates a new texture which reinterprets the data of this
        texture.

        Params:
            format =        Pixel format to interpret the texture as.
            type =          The texture type to interpret the texture as.
            baseLevel =     The base mip level to interpret
            baseSlice =     The base array slice to interpret
            levels =        The levels to interpret.
            slices =        The slices to interpret.
        
        Returns:
            A new $(D NioTexture) on success,
            $(D null) otherwise.
    */
    override NioTexture createView(NioPixelFormat format, NioTextureType type, uint baseLevel = 0, uint baseSlice = 0, uint levels = 1, uint slices = 1) {
        auto createInfo = VkImageViewInfo(
            format: format,
            type: type,
            baseLevel: baseLevel,
            levels: levels,
            baseSlice: baseSlice,
            slices: slices
        );
        auto view = .tryCreateImageView(device.handle, image_, createInfo);
        return view ? nogc_new!NvkTextureView(this, createInfo, view) : null;
    }
}

/**
    A customizable view into a texture's data.
*/
class NvkTextureView : NioTexture {
private:
@nogc:
    VkImageViewInfo         desc_;
    NvkTexture              parent_;
    VkImageView             view_;
    VkImageLayout           layout_;

    void onLabelSet(string label) {
        this.setDebugName(VK_OBJECT_TYPE_IMAGE_VIEW, view_, label);
    }

public:

    /// Implements NioDeviceObject and RefCounted.
    mixin DeviceObjectImpl!();

    /**
        Underlying Vulkan Image Layout.
    */
    final @property VkImageLayout layout() => layout_;
    final @property void layout(VkImageLayout value) {
        layout_ = value;
    }

    /**
        The pixel format of the texture.
    */
    override @property NioPixelFormat format() => desc_.format;

    /**
        The type of the texture.
    */
    override @property NioTextureType type() => desc_.type;

    /**
        The usage flags of the texture.
    */
    override @property NioTextureUsage usage() => parent_.usage;

    /**
        Width of the texture in pixels.
    */
    override @property uint width() => parent_.width;

    /**
        Height of the texture in pixels.
    */
    override @property uint height() => parent_.height;

    /**
        Depth of the texture in pixels.
    */
    override @property uint depth() => parent_.depth;

    /**
        Array layer count of the texture.
    */
    override @property uint slices() => desc_.slices;

    /**
        Mip level count of the texture.
    */
    override @property uint levels() => desc_.levels;

    /**
        Whether the texture can be shared between process boundaries.
    */
    override @property bool isShareable() => false;
    
    /// Destructor
    ~this() {
        parent_.release();
        vkDestroyImageView(device.handle, view_, null);
        this.view_ = null;
    }

    /**
        Constructs a new texture view.

        Params:
            parent =    The parent texture.
            desc =      The descriptor used to create the view.
            view =      The image view.
    */
    this(NvkTexture parent, VkImageViewInfo desc, VkImageView view) {
        this.device_ = parent_.device;
        this.parent_ = parent;
        this.desc_ = desc;
        this.view_ = view;

        parent_.retain();
    }

    /**
        Uploads data to the texture using a device-internal
        transfer queue.

        This is overall a slow operation, uploading via
        a $(D NioTransferCommandEncoder) is recommended.

        Params:
            region =    The region of the texture to upload to.
            level =     The mipmap level of the texture to upload to.
            slice =     The array slice of the texture to upload to, for non-array textures, set to 0.
            data =      The data to upload.
            rowStride = The stride of a single row of pixels.
    */
    override NioTexture upload(NioRegion3D region, uint level, uint slice, void[] data, uint rowStride) {
        return null;
    }

    /**
        Downloads data from a texture using a device-internal
        transfer queue.

        This is overall a slow operation, downloading via
        a $(D NioTransferCommandEncoder) is recommended.
        
        Params:
            region =    Region to download
            level =     Mip level to download
            slice =     Array slice to download
            rowStride = The stride of a single row of pixels.
        
        Returns:
            A nogc slice of data on success,
            $(D null) otherwise.
    */
    override void[] download(NioRegion3D region, uint level, uint slice, uint rowStride) {
        return null;
    }

    /**
        Creates a new texture which reinterprets the data of this
        texture.

        Params:
            format =    Pixel format to interpret the texture as.
        
        Returns:
            A new $(D NioTexture) on success,
            $(D null) otherwise.
    */
    override NioTexture createView(NioPixelFormat format) {
        return parent_.createView(format);
    }

    /**
        Creates a new texture which reinterprets the data of this
        texture.

        Params:
            format =        Pixel format to interpret the texture as.
            type =          The texture type to interpret the texture as.
            baseLevel =     The base mip level to interpret
            baseSlice =     The base array slice to interpret
            levels =        The levels to interpret.
            slices =        The slices to interpret.
        
        Returns:
            A new $(D NioTexture) on success,
            $(D null) otherwise.
    */
    override NioTexture createView(NioPixelFormat format, NioTextureType type, uint baseLevel = 0, uint baseSlice = 0, uint levels = 1, uint slices = 1) {
        return parent_.createView(format, type, baseLevel, baseSlice, levels, slices);
    }
}




//---------------------------------------------------------------------------//
//                               Image Creation
//---------------------------------------------------------------------------//


/**
    An allocated texture with backing memory.
*/
struct VkImageInfo {
public:
@nogc:

    /**
        The descriptor used to create the buffer.
    */
    NioTextureDescriptor    desc;

    /**
        The Vulkan Image.
    */
    VkImage                 image;

    /**
        The Vulkan Image View.
    */
    VkImageView             view;

    /**
        The layout of the image.
    */
    VkImageLayout           layout;

    /**
        The allocator which created the buffer.
    */
    NvkAllocator            allocator;

    /**
        The memory allocation.
    */
    NvkAllocation           allocation;

    /**
        Is the allocation shared (able to be passed between processes)
    */
    bool                    isShared;
}

VkImageInfo tryCreateImageShared(VkDevice device, NioTextureDescriptor desc,
                                 NvkAllocator allocator) @nogc {
    
    // TODO: Handle SHARED_HANDLE_TYPE
    enum NIO_VK_SHARED_HANDLE_TYPE = VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT;

    VkImageInfo result = {
        allocator: allocator,
        desc: desc,
        isShared: true,
    };

    auto externInfo = VkExternalMemoryImageCreateInfo(
        handleTypes: NIO_VK_SHARED_HANDLE_TYPE
    );
    auto createInfo = VkImageCreateInfo(
        pNext: &externInfo,
        imageType: desc.type.toVkImageType(),
        format: desc.format.toVkFormat(),
        extent: VkExtent3D(desc.width, desc.height, desc.depth),
        mipLevels: desc.levels,
        arrayLayers: desc.slices,
        samples: VK_SAMPLE_COUNT_1_BIT,
        tiling: VK_IMAGE_TILING_OPTIMAL,
        usage: desc.usage.toVkImageUsage(desc.format),
        sharingMode: VK_SHARING_MODE_EXCLUSIVE,
        initialLayout: VK_IMAGE_LAYOUT_UNDEFINED
    );

    // Attempt to create image.
    if (vkCreateImage(device, &createInfo, null, result.image) != VK_SUCCESS)
        return VkImageInfo.init;

    result.layout = createInfo.initialLayout;

    // Attempt to allocate memory for our texture.
    VkMemoryRequirements memRequirement;
    vkGetImageMemoryRequirements(device, result.image, &memRequirement);

    VkMemoryAllocateFlags flags = desc.storage.toVkMemoryProperties();
    ptrdiff_t type = allocator.getTypeForMasked(flags, memRequirement.memoryTypeBits);

    auto exportInfo = VkExportMemoryAllocateInfo(handleTypes: NIO_VK_SHARED_HANDLE_TYPE);
    result.allocation = allocator.malloc_unique(VkMemoryAllocateInfo(
        pNext: &exportInfo,
        allocationSize: memRequirement.size,
        memoryTypeIndex: cast(uint)type,
    ));

    // Allocation failed!
    if (!result.allocation.memory) {
        vkDestroyImage(device, result.image, null);
        return VkImageInfo.init;
    }

    vkBindImageMemory(
        device, 
        result.image, 
        result.allocation.memory.handle,
        result.allocation.offset
    );

    // Try creating the image view.
    result.view = tryCreateImageView(device, result.image, VkImageViewInfo(
        format: desc.format,
        type: desc.type,
        baseLevel: 0,
        levels: desc.levels,
        baseSlice: 0,
        slices: desc.slices
    ));
    if (!result.view) {
        allocator.free(result.allocation);
        vkDestroyImage(device, result.image, null);
        return VkImageInfo.init;
    }
    return result;
}

/**
    Attempts to create a new image and allocate the neccesary memory for it.
*/
VkImageInfo tryCreateImage(VkDevice device, NioTextureDescriptor desc,
                           NvkAllocator allocator) @nogc {
    VkImageInfo result = {
        allocator: allocator,
        desc: desc,
        isShared: false,
    };
    auto createInfo = VkImageCreateInfo(
        imageType: desc.type.toVkImageType(),
        format: desc.format.toVkFormat(),
        extent: VkExtent3D(desc.width, desc.height, desc.depth),
        mipLevels: desc.levels,
        arrayLayers: desc.slices,
        samples: VK_SAMPLE_COUNT_1_BIT,
        tiling: VK_IMAGE_TILING_OPTIMAL,
        usage: desc.usage.toVkImageUsage(desc.format),
        sharingMode: VK_SHARING_MODE_EXCLUSIVE,
        initialLayout: VK_IMAGE_LAYOUT_UNDEFINED
    );

    // Attempt to create image.
    if (vkCreateImage(device, &createInfo, null, result.image) != VK_SUCCESS)
        return VkImageInfo.init;

    result.layout = createInfo.initialLayout;

    // Attempt to allocate memory for our texture.
    VkMemoryRequirements memRequirement;
    vkGetImageMemoryRequirements(device, result.image, &memRequirement);

    VkMemoryAllocateFlags flags = desc.storage.toVkMemoryProperties();
    ptrdiff_t type = allocator.getTypeForMasked(flags, memRequirement.memoryTypeBits);
    result.allocation = allocator.malloc_unique(VkMemoryAllocateInfo(
        allocationSize: memRequirement.size,
        memoryTypeIndex: cast(uint)type,
    ));

    // Allocation failed!
    if (!result.allocation.memory) {
        vkDestroyImage(device, result.image, null);
        return VkImageInfo.init;
    }

    vkBindImageMemory(
        device, 
        result.image, 
        result.allocation.memory.handle,
        result.allocation.offset
    );

    // Try creating the image view.
    result.view = tryCreateImageView(device, result.image, VkImageViewInfo(
        format: desc.format,
        type: desc.type,
        baseLevel: 0,
        levels: desc.levels,
        baseSlice: 0,
        slices: desc.slices
    ));
    if (!result.view) {
        allocator.free(result.allocation);
        vkDestroyImage(device, result.image, null);
        return VkImageInfo.init;
    }
    return result;
}

/**
    A struct that describes the layout of an image view.
*/
struct VkImageViewInfo {
    NioPixelFormat format;
    NioTextureType type;
    uint baseLevel;
    uint levels;
    uint baseSlice;
    uint slices;
}

/**
    Attempts to create an image view.

    Params:
        device =        The Vulkan device.
        info =          Information about the image.
        baseLevel =     Base level to create a view for.
        levels =        Levels to create a view for.
        baseSlices =    Base slice to create a view for.
        slices =        Slices to create a view for.
*/
VkImageView tryCreateImageView(VkDevice device, VkImage image,
                               VkImageViewInfo info) @nogc {
    auto createInfo = VkImageViewCreateInfo(
        image: image,
        viewType: info.type.toVkImageViewType(),
        format: info.format.toVkFormat(),
        components: VkComponentMapping(
            VK_COMPONENT_SWIZZLE_IDENTITY, 
            VK_COMPONENT_SWIZZLE_IDENTITY, 
            VK_COMPONENT_SWIZZLE_IDENTITY, 
            VK_COMPONENT_SWIZZLE_IDENTITY
        ),
        subresourceRange: VkImageSubresourceRange(
            info.format.toVkAspect(), 
            info.baseLevel, 
            info.levels, 
            info.baseSlice, 
            info.slices
        )
    );
    VkImageView result;
    if (vkCreateImageView(device, &createInfo, null, result) == VK_SUCCESS)
        return result;

    return null;
}




//---------------------------------------------------------------------------//
//                               Type Conversion
//---------------------------------------------------------------------------//

/**
    Converts a $(D NioTextureType) type to its $(D VkImageType) equivalent.

    Params:
        type = The $(D NioTextureType)
    
    Returns:
        The $(D VkImageType) equivalent.
*/
pragma(inline, true)
VkImageType toVkImageType(NioTextureType type) @nogc {
    final switch(type) with(NioTextureType) {
        case type1D, type1DArray:                       return VK_IMAGE_TYPE_1D;
        case type2D, type2DArray, 
             type2DMultisample, type2DMultisampleArray, 
             typeCube, typeCubeArray:                   return VK_IMAGE_TYPE_2D;
        case type3D:                                    return VK_IMAGE_TYPE_3D;
    }
}

/**
    Converts a $(D NioTextureType) type to its $(D VkImageViewType) equivalent.

    Params:
        type = The $(D NioTextureType)
    
    Returns:
        The $(D VkImageViewType) equivalent.
*/
pragma(inline, true)
VkImageViewType toVkImageViewType(NioTextureType type) @nogc {
    final switch(type) with(NioTextureType) {
        case type1D:                                return VK_IMAGE_VIEW_TYPE_1D;
        case type1DArray:                           return VK_IMAGE_VIEW_TYPE_1D_ARRAY;
        case type2D, type2DMultisample:             return VK_IMAGE_VIEW_TYPE_2D;
        case type2DArray, type2DMultisampleArray:   return VK_IMAGE_VIEW_TYPE_2D_ARRAY;
        case type3D:                                return VK_IMAGE_VIEW_TYPE_3D;
        case typeCube:                              return VK_IMAGE_VIEW_TYPE_CUBE;
        case typeCubeArray:                         return VK_IMAGE_VIEW_TYPE_CUBE_ARRAY;
    }
}

/**
    Converts a $(D NioTextureUsage) bitmask to its $(D VkImageUsageFlags) equivalent.

    Params:
        usage = The $(D NioTextureUsage)
    
    Returns:
        The $(D VkImageUsageFlags) equivalent.
*/
pragma(inline, true)
VkImageUsageFlags toVkImageUsage(NioTextureUsage usage, NioPixelFormat format) @nogc {
    VkImageUsageFlags result = 0;
    if (usage & NioTextureUsage.transfer)
        result |= VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT;

    if (usage & NioTextureUsage.sampled)
        result |= VK_IMAGE_USAGE_SAMPLED_BIT;

    if (usage & NioTextureUsage.attachment) {
        switch(format) with(NioPixelFormat) {
            case depth24Stencil8:       result |= VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT; break;
            case depth32Stencil8:       result |= VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT; break;
            case x24Stencil8:           result |= VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT; break;
            case x32Stencil8:           result |= VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT; break;
            case stencil8:              result |= VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT; break;
            case depth16Unorm:          result |= VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT; break;
            case depth32Float:          result |= VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT; break;
            default:                    result |= VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT; break;
        }
    }

    if (usage & NioTextureUsage.videoEncode)
        result |= VK_IMAGE_USAGE_VIDEO_ENCODE_SRC_BIT_KHR | VK_IMAGE_USAGE_VIDEO_ENCODE_DST_BIT_KHR;

    if (usage & NioTextureUsage.videoDecode)
        result |= VK_IMAGE_USAGE_VIDEO_DECODE_SRC_BIT_KHR | VK_IMAGE_USAGE_VIDEO_DECODE_DST_BIT_KHR;

    return result;
}