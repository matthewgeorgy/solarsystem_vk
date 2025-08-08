package main

import fmt 		"core:fmt"
import glfw 	"vendor:glfw"
import vk		"vendor:vulkan"
import win32 	"core:sys/windows"

SCR_WIDTH	:: 1024
SCR_HEIGHT	:: 768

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

	if vk.CreateInstance(&InstanceCi, nil, &Instance) != .SUCCESS
	{
		fmt.println("Failed to create instance")
		return
	}

	vk.load_proc_addresses(Instance)

	///////////////////////////////////////////////////////////////////////////
	// Surface

	Surface : vk.SurfaceKHR

	SurfaceCi := vk.Win32SurfaceCreateInfoKHR {
		sType = .WIN32_SURFACE_CREATE_INFO_KHR,
		hwnd = glfw.GetWin32Window(Window),
		hinstance = cast(vk.HANDLE)win32.GetModuleHandleW(nil),
	}

	if glfw.CreateWindowSurface(Instance, Window, nil, &Surface) != .SUCCESS
	{
		fmt.println("Failed to create surface")
		return
	}

	///////////////////////////////////////////////////////////////////////////
	// Physical device

	DeviceCount : u32 = 1
	PhysicalDevice : vk.PhysicalDevice

	// TODO(matthew): Technically incorrect, but I only have one GPU...
	vk.EnumeratePhysicalDevices(Instance, &DeviceCount, &PhysicalDevice)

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
	DeviceExtensions := [?]cstring {
		"VK_KHR_swapchain",
	}
	QueueCis : [dynamic]vk.DeviceQueueCreateInfo
	QueuePriority : f32 = 1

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

	DeviceFeatures : vk.PhysicalDeviceFeatures

	vk.GetPhysicalDeviceFeatures(PhysicalDevice, &DeviceFeatures)

	DeviceCi := vk.DeviceCreateInfo {
		sType = .DEVICE_CREATE_INFO,
		enabledExtensionCount = len(DeviceExtensions),
		ppEnabledExtensionNames = &DeviceExtensions[0],
		pQueueCreateInfos = raw_data(QueueCis),
		queueCreateInfoCount = cast(u32)len(QueueCis),
		pEnabledFeatures = &DeviceFeatures,
	}

	if vk.CreateDevice(PhysicalDevice, &DeviceCi, nil, &Device) != .SUCCESS
	{
		fmt.println("Failed to create logical device")
		return
	}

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
		presentMode = .FIFO,
	}

	Swapchain : vk.SwapchainKHR

	if vk.CreateSwapchainKHR(Device, &SwapchainCi, nil, &Swapchain) != .SUCCESS
	{
		fmt.println("Failed to create swapchain")
		return
	}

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
	// Main loop

	for !glfw.WindowShouldClose(Window)
	{
		glfw.PollEvents()
		ProcessInput(Window)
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

