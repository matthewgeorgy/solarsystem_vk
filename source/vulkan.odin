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

