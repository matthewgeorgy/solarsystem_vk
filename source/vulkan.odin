package main

import fmt 		"core:fmt"
import glfw 	"vendor:glfw"
import vk		"vendor:vulkan"
import win32 	"core:sys/windows"
import libc		"core:c/libc"
import stbi 	"vendor:stb/image"
import mem		"core:mem"

instance :: struct
{
	Instance : vk.Instance,
	Surface : vk.SurfaceKHR,
}

CreateInstance :: proc(Window : glfw.WindowHandle) -> instance
{
	Instance : instance

	///////////////////////////////////////////////////////////////////////////
	// Initialize Vulkan DLL

	VulkanDLL := win32.LoadLibraryW(win32.utf8_to_wstring("vulkan-1.dll"))
	GetInstanceProcAddress := auto_cast win32.GetProcAddress(VulkanDLL, "vkGetInstanceProcAddr")

	if GetInstanceProcAddress == nil
	{
		fmt.println("GetInstanceProcAddress not loaded...!")
	}

	vk.load_proc_addresses_global(GetInstanceProcAddress)

	///////////////////////////////////////////////////////////////////////////
	// Instance & app

	AppInfo := vk.ApplicationInfo {
		sType = .APPLICATION_INFO,
		pApplicationName = "SolarSystem",
		applicationVersion = vk.MAKE_VERSION(1, 0, 0),
		pEngineName = "No engine",
		engineVersion = vk.MAKE_VERSION(1, 0, 0),
		apiVersion = vk.API_VERSION_1_3,
	}

	GlfwExtensions := glfw.GetRequiredInstanceExtensions()

	InstanceCi := vk.InstanceCreateInfo {
		sType = .INSTANCE_CREATE_INFO,
		pApplicationInfo = &AppInfo,
		ppEnabledExtensionNames = raw_data(GlfwExtensions),
		enabledExtensionCount = cast(u32)len(GlfwExtensions),
	}

	when ODIN_DEBUG
	{
		ValidationLayers := [?]cstring {
			"VK_LAYER_KHRONOS_validation",
		}

		InstanceCi.ppEnabledLayerNames = &ValidationLayers[0]
		InstanceCi.enabledLayerCount = len(ValidationLayers)
	}

	VK_CHECK(vk.CreateInstance(&InstanceCi, nil, &Instance.Instance))

	vk.load_proc_addresses(Instance.Instance)

	///////////////////////////////////////////////////////////////////////////
	// Surface

	SurfaceCi := vk.Win32SurfaceCreateInfoKHR {
		sType = .WIN32_SURFACE_CREATE_INFO_KHR,
		hwnd = glfw.GetWin32Window(Window),
		hinstance = cast(vk.HANDLE)win32.GetModuleHandleW(nil),
	}

	VK_CHECK(glfw.CreateWindowSurface(Instance.Instance, Window, nil, &Instance.Surface))

	return Instance
}

device :: struct
{
	PhysicalDevice : vk.PhysicalDevice,
	Device : vk.Device,
	DeviceProperties : vk.PhysicalDeviceProperties,
	MemoryProperties : vk.PhysicalDeviceMemoryProperties,

	GraphicsFamily : u32,
	PresentFamily : u32,

	GraphicsQueue : vk.Queue,
	PresentQueue : vk.Queue,

	CommandPool : vk.CommandPool,
	CommandBuffers : [FRAMEBUFFER_COUNT]vk.CommandBuffer,

	GlobalDescriptorSet : ^descriptor_set,
}

CreateDevice :: proc(Instance : instance) -> device
{
	Device : device

	///////////////////////////////////////////////////////////////////////////
	// Physical device

	DeviceCount : u32 = 1
	PhysicalDevice : vk.PhysicalDevice
	MemoryProperties : vk.PhysicalDeviceMemoryProperties

	// TODO(matthew): Technically incorrect, but I only have one GPU...
	vk.EnumeratePhysicalDevices(Instance.Instance, &DeviceCount, &Device.PhysicalDevice)

	vk.GetPhysicalDeviceProperties(Device.PhysicalDevice, &Device.DeviceProperties)
	vk.GetPhysicalDeviceMemoryProperties(Device.PhysicalDevice, &Device.MemoryProperties)

	///////////////////////////////////////////////////////////////////////////
	// Queue families

	QueueFamilyCount : u32
	TempGraphics : u32 = 0xFFFFFFFF
	TempPresent : u32 = 0xFFFFFFFF
	GraphicsFamily : u32
	PresentFamily : u32
	QueueFamilyProperties : []vk.QueueFamilyProperties
	PresentSupport : b32

	vk.GetPhysicalDeviceQueueFamilyProperties(Device.PhysicalDevice, &QueueFamilyCount, nil)
	QueueFamilyProperties = make([]vk.QueueFamilyProperties, QueueFamilyCount)
	vk.GetPhysicalDeviceQueueFamilyProperties(Device.PhysicalDevice, &QueueFamilyCount, raw_data(QueueFamilyProperties))

	for Queue, Idx in QueueFamilyProperties
	{
		if .GRAPHICS in Queue.queueFlags
		{
			TempGraphics = u32(Idx)
		}

		PresentSupport = false
		vk.GetPhysicalDeviceSurfaceSupportKHR(Device.PhysicalDevice, u32(Idx), Instance.Surface, &PresentSupport)
		if PresentSupport
		{
			TempPresent = u32(Idx)
		}
	}

	Device.GraphicsFamily = TempGraphics
	Device.PresentFamily = TempPresent

	///////////////////////////////////////////////////////////////////////////
	// Logical device

	DeviceExtensions := [?]cstring { "VK_KHR_swapchain", "VK_KHR_dynamic_rendering" }
	QueueCis : [dynamic]vk.DeviceQueueCreateInfo
	QueuePriority : f32 = 1
	DeviceFeatures : vk.PhysicalDeviceFeatures

	// Graphics queue
	{
		QueueCi := vk.DeviceQueueCreateInfo {
			sType = .DEVICE_QUEUE_CREATE_INFO,
			queueFamilyIndex = Device.GraphicsFamily,
			queueCount = 1,
			pQueuePriorities = &QueuePriority,
		}

		append(&QueueCis, QueueCi)
	}

	// Present queue
	{
		QueueCi := vk.DeviceQueueCreateInfo {
			sType = .DEVICE_QUEUE_CREATE_INFO,
			queueFamilyIndex = Device.PresentFamily,
			queueCount = 1,
			pQueuePriorities = &QueuePriority,
		}

		append(&QueueCis, QueueCi)
	}

	vk.GetPhysicalDeviceFeatures(Device.PhysicalDevice, &DeviceFeatures)

	DeviceFeatures13 := vk.PhysicalDeviceVulkan13Features {
		sType = .PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
		dynamicRendering = true,
		synchronization2 = true,
	}

	DeviceFeatures12 := vk.PhysicalDeviceVulkan12Features {
		sType = .PHYSICAL_DEVICE_VULKAN_1_2_FEATURES,
		pNext = &DeviceFeatures13,
		descriptorIndexing = true,
		descriptorBindingSampledImageUpdateAfterBind = true,
		descriptorBindingStorageImageUpdateAfterBind = true,
		descriptorBindingStorageBufferUpdateAfterBind = true,
		descriptorBindingPartiallyBound = true,
		runtimeDescriptorArray = true,
		scalarBlockLayout = true,
	}

	DeviceCi := vk.DeviceCreateInfo {
		sType = .DEVICE_CREATE_INFO,
		pNext = &DeviceFeatures12,
		enabledExtensionCount = len(DeviceExtensions),
		ppEnabledExtensionNames = &DeviceExtensions[0],
		pQueueCreateInfos = raw_data(QueueCis),
		queueCreateInfoCount = cast(u32)len(QueueCis),
		pEnabledFeatures = &DeviceFeatures,
	}

	VK_CHECK(vk.CreateDevice(Device.PhysicalDevice, &DeviceCi, nil, &Device.Device))

	vk.load_proc_addresses(Device.Device)

	///////////////////////////////////////////////////////////////////////////
	// Queues

	vk.GetDeviceQueue(Device.Device, Device.GraphicsFamily, 0, &Device.GraphicsQueue)
	vk.GetDeviceQueue(Device.Device, Device.PresentFamily, 0, &Device.PresentQueue)

	if Device.GraphicsQueue == nil || Device.PresentQueue == nil
	{
		fmt.println("Failed to get queues")
	}

	///////////////////////////////////////////////////////////////////////////
	// Command pool

	CommandPoolCi := vk.CommandPoolCreateInfo {
		sType = .COMMAND_POOL_CREATE_INFO,
		flags = {.RESET_COMMAND_BUFFER},
		queueFamilyIndex = Device.GraphicsFamily,
	}

	VK_CHECK(vk.CreateCommandPool(Device.Device, &CommandPoolCi, nil, &Device.CommandPool))

	///////////////////////////////////////////////////////////////////////////
	// Command buffers

	CommandBufferAi := vk.CommandBufferAllocateInfo {
		sType = .COMMAND_BUFFER_ALLOCATE_INFO,
		commandPool = Device.CommandPool,
		level = .PRIMARY,
		commandBufferCount = FRAMEBUFFER_COUNT,
	}

	VK_CHECK(vk.AllocateCommandBuffers(Device.Device, &CommandBufferAi, &Device.CommandBuffers[0]))

	///////////////////////////////////////////////////////////////////////////
	// Global descriptor set

	Device.GlobalDescriptorSet = new(descriptor_set)
	Device.GlobalDescriptorSet^ = CreateGlobalDescriptorSet(Device)

	return Device
}

swapchain :: struct
{
	Swapchain : vk.SwapchainKHR,
	ColorFormat : vk.Format,
	DepthFormat : vk.Format,

	Images : []vk.Image,
	ImageViews : []vk.ImageView,

	DepthImage : vk.Image,
	DepthImageView : vk.ImageView,
	DepthImageMemory : vk.DeviceMemory,

	AcquireSemaphores : [FRAMEBUFFER_COUNT]vk.Semaphore,
	ReleaseSemaphores : [FRAMEBUFFER_COUNT]vk.Semaphore,
	Fences : [FRAMEBUFFER_COUNT]vk.Fence,
	ImageIndex : u32,
	FrameIndex : u32,
}

CreateSwapchain :: proc(Device : device, Instance : instance) -> swapchain
{
	Swapchain : swapchain

	///////////////////////////////////////////////////////////////////////////
	// Format

	SurfaceFormats : []vk.SurfaceFormatKHR
	SurfaceFormatCount : u32

	vk.GetPhysicalDeviceSurfaceFormatsKHR(Device.PhysicalDevice, Instance.Surface, &SurfaceFormatCount, nil)
	SurfaceFormats = make([]vk.SurfaceFormatKHR, SurfaceFormatCount)
	vk.GetPhysicalDeviceSurfaceFormatsKHR(Device.PhysicalDevice, Instance.Surface, &SurfaceFormatCount, raw_data(SurfaceFormats))

	for Format in SurfaceFormats
	{
		if Format.format == .R8G8B8A8_UNORM ||
		   Format.format == .B8G8R8A8_UNORM
	   {
		   Swapchain.ColorFormat = Format.format
		   break
	   }
	}

	///////////////////////////////////////////////////////////////////////////
	// Swapchain

	GraphicsFamily := Device.GraphicsFamily

	SwapchainCi := vk.SwapchainCreateInfoKHR {
		sType = .SWAPCHAIN_CREATE_INFO_KHR,
		surface = Instance.Surface,
		minImageCount = 2,
		imageFormat = Swapchain.ColorFormat,
		imageColorSpace = .SRGB_NONLINEAR,
		imageExtent = {
			width = SCR_WIDTH,
			height = SCR_HEIGHT,
		},
		imageArrayLayers = 1,
		imageUsage = {.COLOR_ATTACHMENT},
		queueFamilyIndexCount = 1,
		pQueueFamilyIndices = &GraphicsFamily,
		preTransform = {.IDENTITY},
		compositeAlpha = {.OPAQUE},
		presentMode = .IMMEDIATE,
	}

	VK_CHECK(vk.CreateSwapchainKHR(Device.Device, &SwapchainCi, nil, &Swapchain.Swapchain))

	///////////////////////////////////////////////////////////////////////////
	// Swapchain images

	SwapchainImageCount : u32

	vk.GetSwapchainImagesKHR(Device.Device, Swapchain.Swapchain, &SwapchainImageCount, nil)
	Swapchain.Images = make([]vk.Image, SwapchainImageCount)
	Swapchain.ImageViews = make([]vk.ImageView, SwapchainImageCount)
	vk.GetSwapchainImagesKHR(Device.Device, Swapchain.Swapchain, &SwapchainImageCount, raw_data(Swapchain.Images))

	for Image, Idx in Swapchain.Images
	{
		ImageViewCi := vk.ImageViewCreateInfo {
			sType = .IMAGE_VIEW_CREATE_INFO,
			image = Image,
			viewType = .D2,
			format = Swapchain.ColorFormat,
			subresourceRange = {
				aspectMask = {.COLOR},
				layerCount = 1,
				levelCount = 1,
			}
		}

		vk.CreateImageView(Device.Device, &ImageViewCi, nil, &Swapchain.ImageViews[Idx])
		assert(Swapchain.ImageViews[Idx] != 0)
	}

	///////////////////////////////////////////////////////////////////////////
	// Depth buffer

	Swapchain.DepthFormat = .D32_SFLOAT

	DepthImageCi := vk.ImageCreateInfo {
		sType = .IMAGE_CREATE_INFO,
		imageType = .D2,
		format = Swapchain.DepthFormat,
		extent = {SCR_WIDTH, SCR_HEIGHT, 1},
		mipLevels = 1,
		arrayLayers = 1,
		samples = {._1},
		tiling = .OPTIMAL,
		usage = {.DEPTH_STENCIL_ATTACHMENT},
		sharingMode =.EXCLUSIVE,
		queueFamilyIndexCount = 1,
		pQueueFamilyIndices = &GraphicsFamily,
		initialLayout = .UNDEFINED,
	}

	VK_CHECK(vk.CreateImage(Device.Device, &DepthImageCi, nil, &Swapchain.DepthImage))

	DepthImageMemoryRequirements : vk.MemoryRequirements
	vk.GetImageMemoryRequirements(Device.Device, Swapchain.DepthImage, &DepthImageMemoryRequirements)

	DepthImageAi := vk.MemoryAllocateInfo {
		sType = .MEMORY_ALLOCATE_INFO,
		allocationSize = DepthImageMemoryRequirements.size,
		memoryTypeIndex = SelectMemoryType(Device.MemoryProperties, DepthImageMemoryRequirements.memoryTypeBits, {.DEVICE_LOCAL})
	}

	VK_CHECK(vk.AllocateMemory(Device.Device, &DepthImageAi, nil, &Swapchain.DepthImageMemory))

	vk.BindImageMemory(Device.Device, Swapchain.DepthImage, Swapchain.DepthImageMemory, 0)

	DepthImageViewCi := vk.ImageViewCreateInfo {
		sType = .IMAGE_VIEW_CREATE_INFO,
		image = Swapchain.DepthImage,
		viewType = .D2,
		format = DepthImageCi.format,
		subresourceRange = {
			aspectMask = {.DEPTH},
			levelCount = 1,
			layerCount = 1,
		},
	}

	VK_CHECK(vk.CreateImageView(Device.Device, &DepthImageViewCi, nil, &Swapchain.DepthImageView))

	// Transition depth image layout to optimal
	{
		CommandBuffer := BeginCommandList(Device)

		Barrier := vk.ImageMemoryBarrier {
			sType = .IMAGE_MEMORY_BARRIER,
			image = Swapchain.DepthImage,
			oldLayout = .UNDEFINED,
			newLayout = .DEPTH_ATTACHMENT_OPTIMAL,
			srcQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
			dstQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
			subresourceRange = DepthImageViewCi.subresourceRange,
		}

		vk.CmdPipelineBarrier(CommandBuffer, {}, {}, {}, 0, {}, 0, nil, 1, &Barrier)

		SubmitCommandList(Device, CommandBuffer)
	}

	///////////////////////////////////////////////////////////////////////////
	// Sync objects

	SemaphoreCi := vk.SemaphoreCreateInfo {
		sType = .SEMAPHORE_CREATE_INFO,
	}

	FenceCi := vk.FenceCreateInfo {
		sType = .FENCE_CREATE_INFO,
		flags = {.SIGNALED},
	}

	for I in 0..<FRAMEBUFFER_COUNT
	{
		VK_CHECK(vk.CreateSemaphore(Device.Device, &SemaphoreCi, nil, &Swapchain.AcquireSemaphores[I]))
		VK_CHECK(vk.CreateSemaphore(Device.Device, &SemaphoreCi, nil, &Swapchain.ReleaseSemaphores[I]))
		VK_CHECK(vk.CreateFence(Device.Device, &FenceCi, nil, &Swapchain.Fences[I]))
	}

	return Swapchain
}

usage_flag :: enum u32
{
	DEFAULT = 0,	// CPU no access, GPU read/write
	UPLOAD = 1,		// CPU write, GPU read
}

bind_flags :: distinct bit_set[bind_flag; u32]
bind_flag :: enum u32
{
	NONE = 0,
	VERTEX_BUFFER = 1,
	INDEX_BUFFER = 2,
	SHADER_RESOURCE = 3,
}

buffer_desc :: struct
{
	Size : vk.DeviceSize,
	Usage : usage_flag,
	BindFlags : bind_flags,
}

buffer :: struct
{
	Handle : vk.Buffer,
	Memory : vk.DeviceMemory,

	Size : vk.DeviceSize,
	Data : rawptr, // only used for UPLOAD buffers

	BindlessID : u32,
}

CreateBuffer :: proc(Device : device, Desc : ^buffer_desc, InitialData : rawptr = nil) -> buffer
{
	Buffer := _CreateBuffer(Device, Desc)

	if InitialData != nil
	{
		if Desc.Usage == .DEFAULT
		{
			StagingDesc := buffer_desc {
				Size = Desc.Size,
				Usage = .UPLOAD,
			}

			StagingBuffer := _CreateBuffer(Device, &StagingDesc)

			_MapAndCopyBufferData(Device, StagingBuffer, InitialData)

			CopyBuffer(Device, StagingBuffer, Buffer)

			vk.FreeMemory(Device.Device, StagingBuffer.Memory, nil)
			vk.DestroyBuffer(Device.Device, StagingBuffer.Handle, nil)
		}
		else
		{
			vk.MapMemory(Device.Device, Buffer.Memory, 0, Buffer.Size, {}, &Buffer.Data)
			libc.memcpy(Buffer.Data, InitialData, uint(Buffer.Size))
		}
	}
	else
	{
		if Desc.Usage == .UPLOAD
		{
			vk.MapMemory(Device.Device, Buffer.Memory, 0, Buffer.Size, {}, &Buffer.Data)
		}
	}

	if .SHADER_RESOURCE in Desc.BindFlags
	{
		UpdateDescriptorSet(Device, &Buffer)
	}

	return Buffer
}

_MapAndCopyBufferData :: proc(Device : device, Buffer : buffer, SrcData : rawptr)
{
	Ptr : rawptr

	vk.MapMemory(Device.Device, Buffer.Memory, 0, Buffer.Size, {}, &Ptr)
	libc.memcpy(Ptr, SrcData, uint(Buffer.Size))
	vk.UnmapMemory(Device.Device, Buffer.Memory)
}

_CreateBuffer :: proc(Device : device, Desc : ^buffer_desc) -> buffer
{
	Buffer : buffer

	UsageFlags : vk.BufferUsageFlags
	MemoryFlags : vk.MemoryPropertyFlags

	// Bind flags, which Vulkan calls 'usage flags'
	if .VERTEX_BUFFER in Desc.BindFlags
	{
		UsageFlags += {.VERTEX_BUFFER}
	}
	if .INDEX_BUFFER in Desc.BindFlags
	{
		UsageFlags += {.INDEX_BUFFER}
	}
	if .SHADER_RESOURCE in Desc.BindFlags
	{
		UsageFlags += {.STORAGE_BUFFER}
	}

	if Desc.Usage == .DEFAULT
	{
		MemoryFlags += {.DEVICE_LOCAL}
		UsageFlags += {.TRANSFER_DST}
	}
	else if Desc.Usage == .UPLOAD
	{
		MemoryFlags += {.HOST_VISIBLE, .HOST_COHERENT}
		UsageFlags += {.TRANSFER_SRC}
	}

	BufferCi := vk.BufferCreateInfo {
		sType = .BUFFER_CREATE_INFO,
		size = Desc.Size,
		sharingMode = .EXCLUSIVE,
		usage = UsageFlags,
	}

	VK_CHECK(vk.CreateBuffer(Device.Device, &BufferCi, nil, &Buffer.Handle))

	MemoryRequirements : vk.MemoryRequirements
	vk.GetBufferMemoryRequirements(Device.Device, Buffer.Handle, &MemoryRequirements)

	MemoryTypeIndex := SelectMemoryType(Device.MemoryProperties, MemoryRequirements.memoryTypeBits, MemoryFlags)

	BufferAi := vk.MemoryAllocateInfo {
		sType = .MEMORY_ALLOCATE_INFO,
		allocationSize = MemoryRequirements.size,
		memoryTypeIndex = MemoryTypeIndex,
	}

	VK_CHECK(vk.AllocateMemory(Device.Device, &BufferAi, nil, &Buffer.Memory))

	vk.BindBufferMemory(Device.Device, Buffer.Handle, Buffer.Memory, 0)

	Buffer.Size = Desc.Size

	return Buffer
}

CopyBuffer :: proc(Device : device, SrcBuffer, DstBuffer : buffer)
{
	CommandBuffer := BeginCommandList(Device)

	CopyRegion := vk.BufferCopy {
		size = SrcBuffer.Size,
	}

	vk.CmdCopyBuffer(CommandBuffer, SrcBuffer.Handle, DstBuffer.Handle, 1, &CopyRegion)

	SubmitCommandList(Device, CommandBuffer)
}

BeginCommandList :: proc(Device : device) -> vk.CommandBuffer
{
	CommandBuffer : vk.CommandBuffer

	CommandBufferAi := vk.CommandBufferAllocateInfo {
		sType = .COMMAND_BUFFER_ALLOCATE_INFO,
		level = .PRIMARY,
		commandPool = Device.CommandPool,
		commandBufferCount = 1,
	}

	VK_CHECK(vk.AllocateCommandBuffers(Device.Device, &CommandBufferAi, &CommandBuffer))

	BeginInfo := vk.CommandBufferBeginInfo {
		sType = .COMMAND_BUFFER_BEGIN_INFO,
		flags = {.ONE_TIME_SUBMIT},
	}

	vk.BeginCommandBuffer(CommandBuffer, &BeginInfo)

	return CommandBuffer
}

SubmitCommandList :: proc(Device : device, CommandBuffer : vk.CommandBuffer)
{
	CommandBuffer := CommandBuffer

	vk.EndCommandBuffer(CommandBuffer)

	SubmitInfo := vk.SubmitInfo {
		sType = .SUBMIT_INFO,
		commandBufferCount = 1,
		pCommandBuffers = &CommandBuffer,
	}

	vk.QueueSubmit(Device.GraphicsQueue, 1, &SubmitInfo, 0)
	vk.QueueWaitIdle(Device.GraphicsQueue)

	vk.FreeCommandBuffers(Device.Device, Device.CommandPool, 1, &CommandBuffer)
}

VK_CHECK :: proc(Result : vk.Result)
{
	assert(Result == .SUCCESS)
}

CreateShader :: proc(Device : vk.Device, Filename : string) -> vk.ShaderModule 
{
	Module : vk.ShaderModule

	WidePath := win32.utf8_to_wstring(Filename)
	File := win32.CreateFileW(WidePath, win32.GENERIC_READ, 0, nil, win32.OPEN_EXISTING, win32.FILE_ATTRIBUTE_NORMAL, nil)

	if File != win32.INVALID_HANDLE_VALUE
	{
		CodeSize : win32.LARGE_INTEGER

		win32.GetFileSizeEx(File, &CodeSize)

		Code := make([]u8, CodeSize)

		win32.ReadFile(File, raw_data(Code), cast(win32.DWORD)CodeSize, nil, nil)

		ModuleCi := vk.ShaderModuleCreateInfo {
			sType = .SHADER_MODULE_CREATE_INFO,
			pCode = cast(^u32)raw_data(Code),
			codeSize = int(CodeSize)
		}

		vk.CreateShaderModule(Device, &ModuleCi, nil, &Module)
	}
	else
	{
		fmt.println("[ERROR] Failed to load shader:", Filename)
	}

	return Module
}

SelectMemoryType :: proc(MemoryProperties : vk.PhysicalDeviceMemoryProperties, TypeFilter : u32, PropertyFlags : vk.MemoryPropertyFlags) -> u32
{
	for I in 0..<MemoryProperties.memoryTypeCount
	{
		if (TypeFilter & (1 << I) != 0) &&
		   (MemoryProperties.memoryTypes[I].propertyFlags & PropertyFlags) == PropertyFlags
	   {
		   return I
	   }
	}

	assert(true, "[ERROR] No compatible memory type found...!")

	return 0
}

// Buffers
BUFFER_BINDING			:: 0
BUFFER_COUNT			:: 1024

// Sampled image
SAMPLED_IMAGE_BINDING	:: 1
SAMPLED_IMAGE_COUNT		:: 1024

// Samplers
SAMPLER_BINDING			:: 2
SAMPLER_COUNT			:: 1024

descriptor_set :: struct
{
	Handle : vk.DescriptorSet,
	Layout : vk.DescriptorSetLayout,

	CurrentBufferID : u32,
	CurrentSampledImageID : u32,
	CurrentSamplerID : u32,
}

CreateGlobalDescriptorSet :: proc(Device : device) -> descriptor_set
{
	GlobalDescriptorSet : descriptor_set

	// Pool
	PoolSizes := [?]vk.DescriptorPoolSize {
		{
			type = .STORAGE_BUFFER,
			descriptorCount = BUFFER_COUNT
		},
		{
			type = .SAMPLED_IMAGE,
			descriptorCount = SAMPLED_IMAGE_COUNT
		},
		{
			type = .SAMPLER,
			descriptorCount = SAMPLER_COUNT
		},
	}

	DescriptorPoolCi := vk.DescriptorPoolCreateInfo {
		sType = .DESCRIPTOR_POOL_CREATE_INFO,
		flags = {.UPDATE_AFTER_BIND},
		maxSets = 1,
		poolSizeCount = len(PoolSizes),
		pPoolSizes = &PoolSizes[0],
	}

	DescriptorPool : vk.DescriptorPool
	VK_CHECK(vk.CreateDescriptorPool(Device.Device, &DescriptorPoolCi, nil, &DescriptorPool))

	LayoutBindings := [?]vk.DescriptorSetLayoutBinding {
		{
			binding = BUFFER_BINDING,
			descriptorType = .STORAGE_BUFFER,
			descriptorCount = BUFFER_COUNT,
			stageFlags = vk.ShaderStageFlags_ALL_GRAPHICS,
		},
		{
			binding = SAMPLED_IMAGE_BINDING,
			descriptorType = .SAMPLED_IMAGE,
			descriptorCount = SAMPLED_IMAGE_COUNT,
			stageFlags = vk.ShaderStageFlags_ALL_GRAPHICS,
		},
		{
			binding = SAMPLER_BINDING,
			descriptorType = .SAMPLER,
			descriptorCount = SAMPLER_COUNT,
			stageFlags = vk.ShaderStageFlags_ALL_GRAPHICS,
		},
	}

	BindingFlags := [?]vk.DescriptorBindingFlags {
		{.PARTIALLY_BOUND, .UPDATE_AFTER_BIND},
		{.PARTIALLY_BOUND, .UPDATE_AFTER_BIND},
		{.PARTIALLY_BOUND, .UPDATE_AFTER_BIND},
	}

	SetLayoutBindingFlags := vk.DescriptorSetLayoutBindingFlagsCreateInfo {
		sType = .DESCRIPTOR_SET_LAYOUT_BINDING_FLAGS_CREATE_INFO,
		bindingCount = len(BindingFlags),
		pBindingFlags = &BindingFlags[0],
	}

	// Global Descriptor set
	{
		DescriptorSetLayoutCi := vk.DescriptorSetLayoutCreateInfo {
			sType = .DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
			pNext = &SetLayoutBindingFlags,
			flags = {.UPDATE_AFTER_BIND_POOL},
			bindingCount = len(LayoutBindings),
			pBindings = &LayoutBindings[0],
		}

		VK_CHECK(vk.CreateDescriptorSetLayout(Device.Device, &DescriptorSetLayoutCi, nil, &GlobalDescriptorSet.Layout))

		// Descriptor set
		DescriptorSetCi := vk.DescriptorSetAllocateInfo {
			sType = .DESCRIPTOR_SET_ALLOCATE_INFO,
			descriptorPool = DescriptorPool,
			descriptorSetCount = 1,
			pSetLayouts = &GlobalDescriptorSet.Layout,
		}

		VK_CHECK(vk.AllocateDescriptorSets(Device.Device, &DescriptorSetCi, &GlobalDescriptorSet.Handle))
	}

	// ID 0 is reserved as being invalid
	GlobalDescriptorSet.CurrentBufferID = 1
	GlobalDescriptorSet.CurrentSampledImageID = 1
	GlobalDescriptorSet.CurrentSamplerID = 1

	return GlobalDescriptorSet
}

UpdateDescriptorSet :: proc {
	UpdateDescriptorSet_Buffer,
	UpdateDescriptorSet_Image,
	UpdateDescriptorSet_Sampler,
}

UpdateDescriptorSet_Buffer :: proc(Device : device, Buffer : ^buffer)
{
	ResourceID := Device.GlobalDescriptorSet.CurrentBufferID
	Device.GlobalDescriptorSet.CurrentBufferID += 1

	BufferInfo := vk.DescriptorBufferInfo {
		buffer = Buffer.Handle,
		offset = 0,
		range = Buffer.Size,
	}

	DescriptorWrite := vk.WriteDescriptorSet {
		sType = .WRITE_DESCRIPTOR_SET,
		dstSet = Device.GlobalDescriptorSet.Handle,
		dstBinding = BUFFER_BINDING,
		dstArrayElement = ResourceID,
		descriptorCount = 1,
		descriptorType = .STORAGE_BUFFER,
		pBufferInfo = &BufferInfo
	}

	vk.UpdateDescriptorSets(Device.Device, 1, &DescriptorWrite, 0, nil)

	Buffer.BindlessID = ResourceID
}

UpdateDescriptorSet_Image :: proc(Device : device, Image : ^image)
{
	ResourceID := Device.GlobalDescriptorSet.CurrentSampledImageID
	Device.GlobalDescriptorSet.CurrentSampledImageID += 1

	// TODO(matthew): For now we only assume SAMPLED_IMAGEs, but later will need
	// support for STORAGE_IMAGEs (UAVs, etc), which will require binding to a
	// different part of the descriptor set.
	ImageInfo := vk.DescriptorImageInfo {
		imageView = Image.View,
		imageLayout = .SHADER_READ_ONLY_OPTIMAL,
	}

	DescriptorWrite := vk.WriteDescriptorSet {
		sType = .WRITE_DESCRIPTOR_SET,
		dstSet = Device.GlobalDescriptorSet.Handle,
		dstBinding = SAMPLED_IMAGE_BINDING,
		dstArrayElement = ResourceID,
		descriptorCount = 1,
		descriptorType = .SAMPLED_IMAGE,
		pImageInfo = &ImageInfo,
	}

	vk.UpdateDescriptorSets(Device.Device, 1, &DescriptorWrite, 0, nil)

	Image.BindlessID = ResourceID
}

UpdateDescriptorSet_Sampler :: proc(Device : device, Sampler : ^sampler)
{
	ResourceID := Device.GlobalDescriptorSet.CurrentSamplerID
	Device.GlobalDescriptorSet.CurrentSamplerID += 1

	ImageInfo := vk.DescriptorImageInfo {
		sampler = Sampler.Handle,
	}

	DescriptorWrite := vk.WriteDescriptorSet {
		sType = .WRITE_DESCRIPTOR_SET,
		dstSet = Device.GlobalDescriptorSet.Handle,
		dstBinding = SAMPLER_BINDING,
		dstArrayElement = ResourceID,
		descriptorCount = 1,
		descriptorType = .SAMPLER,
		pImageInfo = &ImageInfo,
	}

	vk.UpdateDescriptorSets(Device.Device, 1, &DescriptorWrite, 0, nil)

	Sampler.BindlessID = ResourceID
}

image_desc :: struct
{
	Width : u32,
	Height : u32,
	Format : vk.Format,
	Usage : usage_flag,
	BindFlags : bind_flags,
	Cubemap : bool,
}

image :: struct
{
	Handle : vk.Image,
	Memory : vk.DeviceMemory,
	View : vk.ImageView,

	Width : u32,
	Height : u32,
	Format : vk.Format,

	BindlessID : u32,
}

CreateImage :: proc(Device : device, Desc : ^image_desc, InitialData : rawptr = nil) -> image
{
	Image : image

	UsageFlags : vk.ImageUsageFlags
	MemoryFlags : vk.MemoryPropertyFlags
	CreateFlags : vk.ImageCreateFlags
	LayerCount : u32 = 1

	if .SHADER_RESOURCE in Desc.BindFlags
	{
		UsageFlags += {.SAMPLED}
	}

	if Desc.Usage == .DEFAULT
	{
		MemoryFlags += {.DEVICE_LOCAL}
		UsageFlags += {.TRANSFER_DST}
	}

	if Desc.Cubemap
	{
		LayerCount = 6
		CreateFlags += {.CUBE_COMPATIBLE}
	}

	ImageCi := vk.ImageCreateInfo {
		sType = .IMAGE_CREATE_INFO,
		imageType = .D2,
		extent = {
			width = Desc.Width,
			height = Desc.Height,
			depth = 1,
		},
		mipLevels = 1,
		arrayLayers = LayerCount,
		format = Desc.Format,
		tiling = .OPTIMAL,
		initialLayout = .UNDEFINED,
		usage = UsageFlags,
		flags = CreateFlags,
		samples = {._1},
		sharingMode = .EXCLUSIVE,
	}

	VK_CHECK(vk.CreateImage(Device.Device, &ImageCi, nil, &Image.Handle))

	MemoryRequirements : vk.MemoryRequirements
	vk.GetImageMemoryRequirements(Device.Device, Image.Handle, &MemoryRequirements)

	MemoryTypeIndex := SelectMemoryType(Device.MemoryProperties, MemoryRequirements.memoryTypeBits, MemoryFlags)

	ImageAi := vk.MemoryAllocateInfo {
		sType = .MEMORY_ALLOCATE_INFO,
		allocationSize = MemoryRequirements.size,
		memoryTypeIndex = MemoryTypeIndex,
	}

	VK_CHECK(vk.AllocateMemory(Device.Device, &ImageAi, nil, &Image.Memory))

	vk.BindImageMemory(Device.Device, Image.Handle, Image.Memory, 0)

	Image.Width = Desc.Width
	Image.Height = Desc.Height
	Image.Format = Desc.Format

	ImageViewCi := vk.ImageViewCreateInfo {
		sType = .IMAGE_VIEW_CREATE_INFO,
		image = Image.Handle,
		format = Image.Format,
		subresourceRange = {
			aspectMask = {.COLOR},
			levelCount = 1,
			layerCount = LayerCount,
		},
	}

	if LayerCount == 1
	{
		ImageViewCi.viewType = .D2
	}
	else if LayerCount == 6
	{
		ImageViewCi.viewType = .CUBE
	}

	VK_CHECK(vk.CreateImageView(Device.Device, &ImageViewCi, nil, &Image.View))

	if InitialData != nil
	{
		LayerSize := vk.DeviceSize(Desc.Width * Desc.Height * 4)
		ImageSize := LayerSize * vk.DeviceSize(LayerCount)

		StagingBufferDesc := buffer_desc {
			Size = ImageSize,
			Usage = .UPLOAD,
		}

		StagingBuffer := CreateBuffer(Device, &StagingBufferDesc, InitialData)

		TransitionImageLayout(Device, Image, .UNDEFINED, .TRANSFER_DST_OPTIMAL, LayerCount)
		CopyBufferToImage(Device, StagingBuffer, Image, LayerCount)
		TransitionImageLayout(Device, Image, .TRANSFER_DST_OPTIMAL, .SHADER_READ_ONLY_OPTIMAL, LayerCount)

		vk.FreeMemory(Device.Device, StagingBuffer.Memory, nil)
		vk.DestroyBuffer(Device.Device, StagingBuffer.Handle, nil)
	}

	// TODO(matthew): See comment in UpdateDescriptorSet_Image...
	UpdateDescriptorSet(Device, &Image)

	return Image
}

TransitionImageLayout :: proc(Device : device, Image : image, OldLayout, NewLayout : vk.ImageLayout, LayerCount : u32 = 1)
{
	CommandBuffer := BeginCommandList(Device)

	SrcStage, DstStage : vk.PipelineStageFlags

	Barrier := vk.ImageMemoryBarrier {
		sType = .IMAGE_MEMORY_BARRIER,
		oldLayout = OldLayout,
		newLayout = NewLayout,
		srcQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
		dstQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
		image = Image.Handle,
		subresourceRange = {
			aspectMask = {.COLOR},
			levelCount = 1,
			layerCount = LayerCount,
		},
		srcAccessMask = {}, // TODO below
		dstAccessMask = {}, // TODO below
	}

	if OldLayout == .UNDEFINED && NewLayout == .TRANSFER_DST_OPTIMAL
	{
		Barrier.srcAccessMask = {}
		Barrier.dstAccessMask = {.TRANSFER_WRITE}
		SrcStage = {.TOP_OF_PIPE}
		DstStage = {.TRANSFER}
	}
	else if OldLayout == .TRANSFER_DST_OPTIMAL && NewLayout == .SHADER_READ_ONLY_OPTIMAL
	{
		Barrier.srcAccessMask = {.TRANSFER_WRITE}
		Barrier.dstAccessMask = {.SHADER_READ}
		SrcStage = {.TRANSFER}
		DstStage = {.FRAGMENT_SHADER}
	}

	vk.CmdPipelineBarrier(CommandBuffer, SrcStage, DstStage, {}, 0, nil, 0, nil, 1, &Barrier)

	SubmitCommandList(Device, CommandBuffer)
}

CopyBufferToImage :: proc(Device : device, Buffer : buffer, Image : image, LayerCount : u32 = 1)
{
	CommandBuffer := BeginCommandList(Device)

	Region := vk.BufferImageCopy {
		imageSubresource = {
			aspectMask = {.COLOR},
			layerCount = LayerCount,
		},
		imageExtent = {
			width = Image.Width,
			height = Image.Height,
			depth = 1,
		},
	}

	vk.CmdCopyBufferToImage(CommandBuffer, Buffer.Handle, Image.Handle, .TRANSFER_DST_OPTIMAL, 1, &Region)

	SubmitCommandList(Device, CommandBuffer)
}

sampler_desc :: struct
{
	Filter : vk.Filter,
	AddressMode : vk.SamplerAddressMode,
}

sampler :: struct
{
	Handle : vk.Sampler,

	BindlessID : u32,
}

CreateSampler :: proc(Device : device, Desc : ^sampler_desc) -> sampler
{
	Sampler : sampler

	SamplerCi := vk.SamplerCreateInfo {
		sType = .SAMPLER_CREATE_INFO,
		minFilter = Desc.Filter,
		magFilter = Desc.Filter,
		addressModeU = Desc.AddressMode,
		addressModeV = Desc.AddressMode,
		addressModeW = Desc.AddressMode,
		anisotropyEnable = true,
		maxAnisotropy = Device.DeviceProperties.limits.maxSamplerAnisotropy,
		borderColor = .INT_OPAQUE_BLACK,
		unnormalizedCoordinates = false,
		compareOp = .ALWAYS,
		mipmapMode = .LINEAR,
		mipLodBias = 0.0,
		minLod = 0.0,
		maxLod = 0.0,
	}

	VK_CHECK(vk.CreateSampler(Device.Device, &SamplerCi, nil, &Sampler.Handle))

	UpdateDescriptorSet(Device, &Sampler)

	return Sampler
}

pipeline_desc :: struct
{
	VS : vk.ShaderModule,
	FS : vk.ShaderModule,
	ColorFormat : vk.Format,
	DepthFormat : vk.Format,
}

pipeline :: struct
{
	Handle : vk.Pipeline,
	Layout : vk.PipelineLayout,
	PushConstantRange : vk.PushConstantRange,
}

CreatePipeline :: proc(Device : device, Desc : ^pipeline_desc) -> pipeline
{
	Pipeline : pipeline

	///////////////////////////////////////////////////////////////////////////
	// Pipeline layout

	DescriptorSetLayouts := [?]vk.DescriptorSetLayout {
		Device.GlobalDescriptorSet.Layout,
	}

	PushConstantRange := vk.PushConstantRange {
		offset = 0,
		size = 128,	
		stageFlags = vk.ShaderStageFlags_ALL_GRAPHICS
	}

	PipelineLayoutCi := vk.PipelineLayoutCreateInfo {
		sType = .PIPELINE_LAYOUT_CREATE_INFO,
		setLayoutCount = len(DescriptorSetLayouts),
		pSetLayouts = &DescriptorSetLayouts[0],
		pushConstantRangeCount = 1,
		pPushConstantRanges = &PushConstantRange,
	}

	VK_CHECK(vk.CreatePipelineLayout(Device.Device, &PipelineLayoutCi, nil, &Pipeline.Layout))

	Pipeline.PushConstantRange = PushConstantRange

	///////////////////////////////////////////////////////////////////////////
	// Pipeline

	ShaderStages := [?]vk.PipelineShaderStageCreateInfo {
		{
			sType = .PIPELINE_SHADER_STAGE_CREATE_INFO,
			stage = {.VERTEX},
			module = Desc.VS,
			pName = "main",
		},
		{
			sType = .PIPELINE_SHADER_STAGE_CREATE_INFO,
			stage = {.FRAGMENT},
			module = Desc.FS,
			pName = "main",
		}
	}

	InputAssembly := vk.PipelineInputAssemblyStateCreateInfo {
		sType = .PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
		topology = .TRIANGLE_LIST,
	}

	VertexInput := vk.PipelineVertexInputStateCreateInfo {
		sType = .PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
	}

	ViewportState := vk.PipelineViewportStateCreateInfo {
		sType = .PIPELINE_VIEWPORT_STATE_CREATE_INFO,
		viewportCount = 1,
		scissorCount = 1,
	}

	RasterizationState := vk.PipelineRasterizationStateCreateInfo {
		sType = .PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
		lineWidth = 1,
	}

	MultisampleState := vk.PipelineMultisampleStateCreateInfo {
		sType = .PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
		rasterizationSamples = {._1},
		minSampleShading = 1,
	}

	DepthStencilState := vk.PipelineDepthStencilStateCreateInfo {
		sType = .PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO,
		depthTestEnable = true,
		depthWriteEnable = true,
		depthCompareOp = .LESS,
		depthBoundsTestEnable = false,
		minDepthBounds = 0.0,
		maxDepthBounds = 1.0,
	}

	ColorAttachmentState := vk.PipelineColorBlendAttachmentState {
		colorWriteMask = {.R, .G, .B, .A},
	}

	ColorBlendState := vk.PipelineColorBlendStateCreateInfo {
		sType = .PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
		attachmentCount = 1,
		pAttachments = &ColorAttachmentState,
	}

	DynamicStates := []vk.DynamicState{.VIEWPORT, .SCISSOR}
	DynamicState := vk.PipelineDynamicStateCreateInfo {
		sType = .PIPELINE_DYNAMIC_STATE_CREATE_INFO,
		dynamicStateCount = cast(u32)len(DynamicStates),
		pDynamicStates = &DynamicStates[0],
	}

	PipelineRenderingCi := vk.PipelineRenderingCreateInfo {
		sType = .PIPELINE_RENDERING_CREATE_INFO,
		colorAttachmentCount = 1,
		pColorAttachmentFormats = &Desc.ColorFormat,
		depthAttachmentFormat = Desc.DepthFormat,
	}

	PipelineCi := vk.GraphicsPipelineCreateInfo {
		sType = .GRAPHICS_PIPELINE_CREATE_INFO,
		pNext = &PipelineRenderingCi,
		stageCount = len(ShaderStages),
		pStages = &ShaderStages[0],
		pVertexInputState = &VertexInput,
		pInputAssemblyState = &InputAssembly,
		pViewportState = &ViewportState,
		pRasterizationState = &RasterizationState,
		pMultisampleState = &MultisampleState,
		pDepthStencilState = &DepthStencilState,
		pColorBlendState = &ColorBlendState,
		pDynamicState = &DynamicState,
		layout = Pipeline.Layout,
		basePipelineHandle = 0,
		basePipelineIndex = -1,
	}

	VK_CHECK(vk.CreateGraphicsPipelines(Device.Device, 0, 1, &PipelineCi, nil, &Pipeline.Handle))

	return Pipeline
}

BeginFrame :: proc(Device : device, Swapchain : ^swapchain) -> (vk.CommandBuffer, u32, u32)
{
	FrameIndex := Swapchain.FrameIndex
	CommandBuffer := Device.CommandBuffers[FrameIndex]

	AcquireSemaphore := Swapchain.AcquireSemaphores[FrameIndex]
	ReleaseSemaphore := Swapchain.ReleaseSemaphores[FrameIndex]
	Fence := Swapchain.Fences[FrameIndex]

	vk.WaitForFences(Device.Device, 1, &Fence, true, max(u64))
	vk.ResetFences(Device.Device, 1, &Fence)

	vk.AcquireNextImageKHR(Device.Device, Swapchain.Swapchain, max(u64), AcquireSemaphore, {}, &Swapchain.ImageIndex)
	vk.ResetCommandBuffer(CommandBuffer, {})

	return CommandBuffer, Swapchain.ImageIndex, FrameIndex
}

PresentFrame :: proc(Device : device, Swapchain : swapchain, CommandBuffer : vk.CommandBuffer)
{
	CommandBuffer := CommandBuffer
	Swapchain := Swapchain
	FrameIndex := Swapchain.FrameIndex
	AcquireSemaphore := Swapchain.AcquireSemaphores[FrameIndex]
	ReleaseSemaphore := Swapchain.ReleaseSemaphores[FrameIndex]
	Fence := Swapchain.Fences[FrameIndex]

	WaitStage := vk.PipelineStageFlags{.COLOR_ATTACHMENT_OUTPUT}

	SubmitInfo := vk.SubmitInfo {
		sType = .SUBMIT_INFO,
		waitSemaphoreCount = 1,
		pWaitSemaphores = &AcquireSemaphore,
		pWaitDstStageMask = &WaitStage,
		signalSemaphoreCount = 1,
		pSignalSemaphores = &ReleaseSemaphore,
		commandBufferCount = 1,
		pCommandBuffers = &CommandBuffer,
	}

	VK_CHECK(vk.QueueSubmit(Device.GraphicsQueue, 1, &SubmitInfo, Fence))

	PresentInfo := vk.PresentInfoKHR{
		sType = .PRESENT_INFO_KHR,
		swapchainCount = 1,
		pSwapchains = &Swapchain.Swapchain,
		pImageIndices = &Swapchain.ImageIndex,
		waitSemaphoreCount = 1,
		pWaitSemaphores = &ReleaseSemaphore,
	}

	vk.QueuePresentKHR(Device.PresentQueue, &PresentInfo)

	Swapchain.FrameIndex = (Swapchain.FrameIndex + 1) % FRAMEBUFFER_COUNT
}

CreateCubemap :: proc(Device : device, Filename : cstring) -> image
{
	CubemapImage : image

	TextureWidth, TextureHeight, NumChannels : i32

	TextureData := stbi.load(Filename, &TextureWidth, &TextureHeight, &NumChannels, 4)

	ByteSize := TextureWidth * TextureHeight * 4

	CubemapData := cast(^u8)libc.malloc(uint(ByteSize * 6))
	Ptr := CubemapData

	for I := 0; I < 6; I += 1
	{
		libc.memcpy(Ptr, TextureData, uint(ByteSize))

		Ptr = mem.ptr_offset(Ptr, ByteSize)
	}

	stbi.image_free(TextureData)

	ImageDesc := image_desc {
		Width = u32(TextureWidth),
		Height = u32(TextureHeight),
		Format = .R8G8B8A8_UNORM,
		Usage = .DEFAULT,
		BindFlags = {.SHADER_RESOURCE},
		Cubemap = true,
	}

	CubemapImage = CreateImage(Device, &ImageDesc, CubemapData)

	return CubemapImage
}

