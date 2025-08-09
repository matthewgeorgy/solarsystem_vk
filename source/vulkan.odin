package main

import fmt 		"core:fmt"
import glfw 	"vendor:glfw"
import vk		"vendor:vulkan"
import win32 	"core:sys/windows"
import libc		"core:c/libc"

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
	MemoryProperties : vk.PhysicalDeviceMemoryProperties,

	GraphicsFamily : u32,
	PresentFamily : u32,

	GraphicsQueue : vk.Queue,
	PresentQueue : vk.Queue,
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

	DeviceExtensions := [?]cstring { "VK_KHR_swapchain", }
	QueueCis : [dynamic]vk.DeviceQueueCreateInfo
	QueuePriority : f32 = 1
	DeviceFeatures : vk.PhysicalDeviceFeatures
	DeviceFeatures13 : vk.PhysicalDeviceVulkan13Features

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

	return Device
}

