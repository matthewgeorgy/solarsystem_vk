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


