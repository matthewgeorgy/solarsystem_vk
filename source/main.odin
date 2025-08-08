package main

import fmt 		"core:fmt"
import glfw 	"vendor:glfw"
import vk		"vendor:vulkan"
import win32 	"core:sys/windows"
import libc		"core:c/libc"

SCR_WIDTH			:: 1024
SCR_HEIGHT			:: 768
FRAMEBUFFER_COUNT 	:: 2

main :: proc()
{
	///////////////////////////////////////////////////////////////////////////
	// GLFW Setup

	glfw.Init()

	glfw.WindowHint(glfw.CLIENT_API, glfw.NO_API)
	glfw.WindowHint(glfw.RESIZABLE, glfw.FALSE)

	Window := glfw.CreateWindow(SCR_WIDTH, SCR_HEIGHT, "SolarSystem", nil, nil)

	glfw.SetFramebufferSizeCallback(Window, WindowResizeCallback)

	///////////////////////////////////////////////////////////////////////////
	// Initialize Vulkan DLL

	VulkanDLL := win32.LoadLibraryW(win32.utf8_to_wstring("vulkan-1.dll"))
	GetInstanceProcAddress := auto_cast win32.GetProcAddress(VulkanDLL, "vkGetInstanceProcAddr")

	if GetInstanceProcAddress == nil
	{
		fmt.println("GetInstanceProcAddress not loaded...!")
		return
	}

	vk.load_proc_addresses_global(GetInstanceProcAddress)

	///////////////////////////////////////////////////////////////////////////
	// Instance & app

	Instance : vk.Instance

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

	VK_CHECK(vk.CreateInstance(&InstanceCi, nil, &Instance))

	vk.load_proc_addresses(Instance)

	///////////////////////////////////////////////////////////////////////////
	// Surface

	Surface : vk.SurfaceKHR

	SurfaceCi := vk.Win32SurfaceCreateInfoKHR {
		sType = .WIN32_SURFACE_CREATE_INFO_KHR,
		hwnd = glfw.GetWin32Window(Window),
		hinstance = cast(vk.HANDLE)win32.GetModuleHandleW(nil),
	}

	VK_CHECK(glfw.CreateWindowSurface(Instance, Window, nil, &Surface))

	///////////////////////////////////////////////////////////////////////////
	// Physical device

	DeviceCount : u32 = 1
	PhysicalDevice : vk.PhysicalDevice
	MemoryProperties : vk.PhysicalDeviceMemoryProperties

	// TODO(matthew): Technically incorrect, but I only have one GPU...
	vk.EnumeratePhysicalDevices(Instance, &DeviceCount, &PhysicalDevice)

	vk.GetPhysicalDeviceMemoryProperties(PhysicalDevice, &MemoryProperties)

	///////////////////////////////////////////////////////////////////////////
	// Queue families

	QueueFamilyCount : u32
	TempGraphics : u32 = 0xFFFFFFFF
	TempPresent : u32 = 0xFFFFFFFF
	GraphicsFamily : u32
	PresentFamily : u32
	QueueFamilyProperties : []vk.QueueFamilyProperties
	PresentSupport : b32

	vk.GetPhysicalDeviceQueueFamilyProperties(PhysicalDevice, &QueueFamilyCount, nil)
	QueueFamilyProperties = make([]vk.QueueFamilyProperties, QueueFamilyCount)
	vk.GetPhysicalDeviceQueueFamilyProperties(PhysicalDevice, &QueueFamilyCount, raw_data(QueueFamilyProperties))

	for Queue, Idx in QueueFamilyProperties
	{
		if .GRAPHICS in Queue.queueFlags
		{
			TempGraphics = u32(Idx)
		}

		PresentSupport = false
		vk.GetPhysicalDeviceSurfaceSupportKHR(PhysicalDevice, u32(Idx), Surface, &PresentSupport)
		if PresentSupport
		{
			TempPresent = u32(Idx)
		}
	}

	GraphicsFamily = TempGraphics
	PresentFamily = TempPresent

	///////////////////////////////////////////////////////////////////////////
	// Logical device

	Device : vk.Device
	DeviceExtensions := [?]cstring { "VK_KHR_swapchain", }
	QueueCis : [dynamic]vk.DeviceQueueCreateInfo
	QueuePriority : f32 = 1
	DeviceFeatures : vk.PhysicalDeviceFeatures
	DeviceFeatures13 : vk.PhysicalDeviceVulkan13Features

	// Graphics queue
	{
		QueueCi := vk.DeviceQueueCreateInfo {
			sType = .DEVICE_QUEUE_CREATE_INFO,
			queueFamilyIndex = GraphicsFamily,
			queueCount = 1,
			pQueuePriorities = &QueuePriority,
		}

		append(&QueueCis, QueueCi)
	}

	// Present queue
	{
		QueueCi := vk.DeviceQueueCreateInfo {
			sType = .DEVICE_QUEUE_CREATE_INFO,
			queueFamilyIndex = PresentFamily,
			queueCount = 1,
			pQueuePriorities = &QueuePriority,
		}

		append(&QueueCis, QueueCi)
	}

	vk.GetPhysicalDeviceFeatures(PhysicalDevice, &DeviceFeatures)

	DeviceFeatures13.sType = .PHYSICAL_DEVICE_VULKAN_1_3_FEATURES
	DeviceFeatures13.dynamicRendering = true

	DeviceCi := vk.DeviceCreateInfo {
		sType = .DEVICE_CREATE_INFO,
		pNext = &DeviceFeatures13,
		enabledExtensionCount = len(DeviceExtensions),
		ppEnabledExtensionNames = &DeviceExtensions[0],
		pQueueCreateInfos = raw_data(QueueCis),
		queueCreateInfoCount = cast(u32)len(QueueCis),
		pEnabledFeatures = &DeviceFeatures,
	}

	VK_CHECK(vk.CreateDevice(PhysicalDevice, &DeviceCi, nil, &Device))

	vk.load_proc_addresses(Device)

	///////////////////////////////////////////////////////////////////////////
	// Queues

	GraphicsQueue, PresentQueue : vk.Queue

	vk.GetDeviceQueue(Device, GraphicsFamily, 0, &GraphicsQueue)
	vk.GetDeviceQueue(Device, PresentFamily, 0, &PresentQueue)

	if GraphicsQueue == nil || PresentQueue == nil
	{
		fmt.println("Failed to get queues")
		return
	}

	///////////////////////////////////////////////////////////////////////////
	// Swapchain

	SurfaceFormats : []vk.SurfaceFormatKHR
	SurfaceFormatCount : u32
	ChosenFormat : vk.Format

	vk.GetPhysicalDeviceSurfaceFormatsKHR(PhysicalDevice, Surface, &SurfaceFormatCount, nil)
	SurfaceFormats = make([]vk.SurfaceFormatKHR, SurfaceFormatCount)
	vk.GetPhysicalDeviceSurfaceFormatsKHR(PhysicalDevice, Surface, &SurfaceFormatCount, raw_data(SurfaceFormats))

	for Format in SurfaceFormats
	{
		if Format.format == .R8G8B8A8_UNORM ||
		   Format.format == .B8G8R8A8_UNORM
	   {
		   ChosenFormat = Format.format
		   break
	   }
	}

	SwapchainCi := vk.SwapchainCreateInfoKHR {
		sType = .SWAPCHAIN_CREATE_INFO_KHR,
		surface = Surface,
		minImageCount = 2,
		imageFormat = ChosenFormat,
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

	Swapchain : vk.SwapchainKHR

	VK_CHECK(vk.CreateSwapchainKHR(Device, &SwapchainCi, nil, &Swapchain))

	///////////////////////////////////////////////////////////////////////////
	// Swapchain images

	SwapchainImages : []vk.Image
	SwapchainImageViews : []vk.ImageView
	SwapchainImageCount : u32

	vk.GetSwapchainImagesKHR(Device, Swapchain, &SwapchainImageCount, nil)
	SwapchainImages = make([]vk.Image, SwapchainImageCount)
	SwapchainImageViews = make([]vk.ImageView, SwapchainImageCount)
	vk.GetSwapchainImagesKHR(Device, Swapchain, &SwapchainImageCount, raw_data(SwapchainImages))

	for Image, Idx in SwapchainImages
	{
		ImageViewCi := vk.ImageViewCreateInfo {
			sType = .IMAGE_VIEW_CREATE_INFO,
			image = Image,
			viewType = .D2,
			format = ChosenFormat,
			subresourceRange = {
				aspectMask = {.COLOR},
				layerCount = 1,
				levelCount = 1,
			}
		}

		vk.CreateImageView(Device, &ImageViewCi, nil, &SwapchainImageViews[Idx])
		assert(SwapchainImageViews[Idx] != 0)
	}

	///////////////////////////////////////////////////////////////////////////
	// Shaders

	VsModule := CreateShader(Device, "build/vert.spv")
	FsModule := CreateShader(Device, "build/frag.spv")

	///////////////////////////////////////////////////////////////////////////
	// Vertex buffers

	VertexBuffer : vk.Buffer
	VertexBufferMemory : vk.DeviceMemory

	Vertices := [?]f32 {
		 0.0, -0.5,		1.0, 0.0, 0.0,
		 0.5,  0.5,		0.0, 1.0, 0.0,
		-0.5,  0.5,		0.0, 0.0, 1.0,
	}

	VertexBufferCi := vk.BufferCreateInfo {
		sType = .BUFFER_CREATE_INFO,
		size = size_of(Vertices),
		usage = {.VERTEX_BUFFER},
		sharingMode = .EXCLUSIVE,
	}

	VK_CHECK(vk.CreateBuffer(Device, &VertexBufferCi, nil, &VertexBuffer))

	MemoryRequirements : vk.MemoryRequirements

	vk.GetBufferMemoryRequirements(Device, VertexBuffer, &MemoryRequirements)

	VertexBufferAi := vk.MemoryAllocateInfo {
		sType = .MEMORY_ALLOCATE_INFO,
		allocationSize = MemoryRequirements.size,
		memoryTypeIndex = SelectMemoryType(MemoryProperties, MemoryRequirements.memoryTypeBits, {.HOST_VISIBLE, .HOST_COHERENT}),
	}

	VK_CHECK(vk.AllocateMemory(Device, &VertexBufferAi, nil, &VertexBufferMemory))

	vk.BindBufferMemory(Device, VertexBuffer, VertexBufferMemory, 0)

	{
		Ptr : rawptr

		vk.MapMemory(Device, VertexBufferMemory, 0, VertexBufferCi.size, {}, &Ptr)
			libc.memcpy(Ptr, &Vertices[0], uint(VertexBufferCi.size))
		vk.UnmapMemory(Device, VertexBufferMemory)
	}

	///////////////////////////////////////////////////////////////////////////
	// Vertex buffer binding

	BindingDesc := vk.VertexInputBindingDescription {
		binding = 0,
		stride = 5 * size_of(f32),
		inputRate = .VERTEX,
	}

	AttribDescs := [2]vk.VertexInputAttributeDescription {
		{
			location = 0,
			binding = 0,
			format = .R32G32_SFLOAT,
			offset = 0,
		},
		{
			location = 1,
			binding = 0,
			format = .R32G32B32_SFLOAT,
			offset = 2 * size_of(f32),
		}
	}

	///////////////////////////////////////////////////////////////////////////
	// Pipeline layout

	PipelineLayoutCi := vk.PipelineLayoutCreateInfo {
		sType = .PIPELINE_LAYOUT_CREATE_INFO,
	}

	PipelineLayout : vk.PipelineLayout

	VK_CHECK(vk.CreatePipelineLayout(Device, &PipelineLayoutCi, nil, &PipelineLayout))

	///////////////////////////////////////////////////////////////////////////
	// Pipeline

	ShaderStages := [?]vk.PipelineShaderStageCreateInfo {
		{
			sType = .PIPELINE_SHADER_STAGE_CREATE_INFO,
			stage = {.VERTEX},
			module = VsModule,
			pName = "main",
		},
		{
			sType = .PIPELINE_SHADER_STAGE_CREATE_INFO,
			stage = {.FRAGMENT},
			module = FsModule,
			pName = "main",
		}
	}

	InputAssembly := vk.PipelineInputAssemblyStateCreateInfo {
		sType = .PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
		topology = .TRIANGLE_LIST,
	}

	VertexInput := vk.PipelineVertexInputStateCreateInfo {
		sType = .PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
		vertexBindingDescriptionCount = 1,
		pVertexBindingDescriptions = &BindingDesc,
		vertexAttributeDescriptionCount = len(AttribDescs),
		pVertexAttributeDescriptions = &AttribDescs[0],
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
		pColorAttachmentFormats = &ChosenFormat,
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
		layout = PipelineLayout,
		basePipelineHandle = 0,
		basePipelineIndex = -1,
	}

	Pipeline : vk.Pipeline

	VK_CHECK(vk.CreateGraphicsPipelines(Device, 0, 1, &PipelineCi, nil, &Pipeline))

	///////////////////////////////////////////////////////////////////////////
	// Command buffers

	CommandPool : vk.CommandPool
	CommandBuffers : [FRAMEBUFFER_COUNT]vk.CommandBuffer

	CommandPoolCi := vk.CommandPoolCreateInfo {
		sType = .COMMAND_POOL_CREATE_INFO,
		flags = {.RESET_COMMAND_BUFFER},
		queueFamilyIndex = GraphicsFamily,
	}

	VK_CHECK(vk.CreateCommandPool(Device, &CommandPoolCi, nil, &CommandPool))

	CommandBufferAi := vk.CommandBufferAllocateInfo {
		sType = .COMMAND_BUFFER_ALLOCATE_INFO,
		commandPool = CommandPool,
		level = .PRIMARY,
		commandBufferCount = FRAMEBUFFER_COUNT,
	}

	VK_CHECK(vk.AllocateCommandBuffers(Device, &CommandBufferAi, &CommandBuffers[0]))

	///////////////////////////////////////////////////////////////////////////
	// Sync objects

	AcquireSemaphores, ReleaseSemaphores : [FRAMEBUFFER_COUNT]vk.Semaphore
	Fences : [FRAMEBUFFER_COUNT]vk.Fence

	SemaphoreCi := vk.SemaphoreCreateInfo {
		sType = .SEMAPHORE_CREATE_INFO,
	}

	FenceCi := vk.FenceCreateInfo {
		sType = .FENCE_CREATE_INFO,
		flags = {.SIGNALED},
	}

	for I in 0..<FRAMEBUFFER_COUNT
	{
		VK_CHECK(vk.CreateSemaphore(Device, &SemaphoreCi, nil, &AcquireSemaphores[I]))
		VK_CHECK(vk.CreateSemaphore(Device, &SemaphoreCi, nil, &ReleaseSemaphores[I]))
		VK_CHECK(vk.CreateFence(Device, &FenceCi, nil, &Fences[I]))
	}

	///////////////////////////////////////////////////////////////////////////
	// Main loop

	ImageIndex : u32
	FrameIndex : u32

	for !glfw.WindowShouldClose(Window)
	{
		glfw.PollEvents()
		ProcessInput(Window)

		CommandBuffer := CommandBuffers[FrameIndex]
		AcquireSemaphore := AcquireSemaphores[FrameIndex]
		ReleaseSemaphore := ReleaseSemaphores[FrameIndex]
		Fence := Fences[FrameIndex]

		vk.WaitForFences(Device, 1, &Fence, true, max(u64))
		vk.ResetFences(Device, 1, &Fence)

		vk.AcquireNextImageKHR(Device, Swapchain, max(u64), AcquireSemaphore, {}, &ImageIndex)
		vk.ResetCommandBuffer(CommandBuffer, {})

		// Command buffer recording goes here
		// ...
		CommandBeginInfo := vk.CommandBufferBeginInfo {sType = .COMMAND_BUFFER_BEGIN_INFO}
		ClearColor := vk.ClearColorValue{float32 = {48.0 / 255, 10.0 / 255, 36.0 / 255, 1.0}}
		ClearValue := vk.ClearValue{color = ClearColor}

		Viewport := vk.Viewport{0, 0, f32(SCR_WIDTH), f32(SCR_HEIGHT), 0, 1}
		Scissor := vk.Rect2D{{0, 0}, {u32(SCR_WIDTH), u32(SCR_HEIGHT)}}

		ColorAttachmentInfo := vk.RenderingAttachmentInfo {
			sType = .RENDERING_ATTACHMENT_INFO,
			imageView = SwapchainImageViews[ImageIndex],
			imageLayout = .ATTACHMENT_OPTIMAL,
			loadOp = .CLEAR,
			storeOp = .STORE,
			clearValue = ClearValue,
		}

		RenderingInfo := vk.RenderingInfo {
			sType = .RENDERING_INFO,
			layerCount = 1,
			colorAttachmentCount = 1,
			pColorAttachments = &ColorAttachmentInfo,
			renderArea = Scissor,
		}

		WriteBarrier := vk.ImageMemoryBarrier {
			sType = .IMAGE_MEMORY_BARRIER,
			dstAccessMask = {.COLOR_ATTACHMENT_WRITE},
			oldLayout = .UNDEFINED,
			newLayout = .COLOR_ATTACHMENT_OPTIMAL,
			image = SwapchainImages[ImageIndex],
			subresourceRange = {
				aspectMask = {.COLOR},
				levelCount = 1,
				layerCount = 1,
			}
		}

		ReadBarrier := vk.ImageMemoryBarrier {
			sType = .IMAGE_MEMORY_BARRIER,
			srcAccessMask = {.COLOR_ATTACHMENT_WRITE},
			oldLayout = .COLOR_ATTACHMENT_OPTIMAL,
			newLayout = .PRESENT_SRC_KHR,
			image = SwapchainImages[ImageIndex],
			subresourceRange = {
				aspectMask = {.COLOR},
				levelCount = 1,
				layerCount = 1,
			}
		}

		Offsets := [1]vk.DeviceSize{}
		VK_CHECK(vk.BeginCommandBuffer(CommandBuffer, &CommandBeginInfo))
			vk.CmdPipelineBarrier(CommandBuffer, {.TOP_OF_PIPE}, {.COLOR_ATTACHMENT_OUTPUT}, {}, 0, nil, 0, nil, 1, &WriteBarrier)
			vk.CmdBeginRendering(CommandBuffer, &RenderingInfo)
			vk.CmdBindPipeline(CommandBuffer, .GRAPHICS, Pipeline)
			vk.CmdSetViewport(CommandBuffer, 0, 1, &Viewport)
			vk.CmdSetScissor(CommandBuffer, 0, 1, &Scissor)
			vk.CmdBindVertexBuffers(CommandBuffer, 0, 1, &VertexBuffer, &Offsets[0])
			vk.CmdDraw(CommandBuffer, 3, 1, 0, 0)
			vk.CmdEndRendering(CommandBuffer)
			vk.CmdPipelineBarrier(CommandBuffer, {.COLOR_ATTACHMENT_OUTPUT}, {.BOTTOM_OF_PIPE}, {}, 0, nil, 0, nil, 1, &ReadBarrier)
		VK_CHECK(vk.EndCommandBuffer(CommandBuffer))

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

		VK_CHECK(vk.QueueSubmit(GraphicsQueue, 1, &SubmitInfo, Fence))

		PresentInfo := vk.PresentInfoKHR{
			sType = .PRESENT_INFO_KHR,
			swapchainCount = 1,
			pSwapchains = &Swapchain,
			pImageIndices = &ImageIndex,
			waitSemaphoreCount = 1,
			pWaitSemaphores = &ReleaseSemaphore,
		}

		vk.QueuePresentKHR(PresentQueue, &PresentInfo)

		FrameIndex = (FrameIndex + 1) % FRAMEBUFFER_COUNT
	}
}

WindowResizeCallback :: proc "c" (Window : glfw.WindowHandle, Width, Height : i32)
{
}

ProcessInput :: proc(Window : glfw.WindowHandle)
{
	if glfw.GetKey(Window, glfw.KEY_ESCAPE) != 0
	{
		glfw.SetWindowShouldClose(Window, glfw.TRUE)
	}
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

