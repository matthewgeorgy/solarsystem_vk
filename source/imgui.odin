package main

import glfw 	"vendor:glfw"
import vk		"vendor:vulkan"

imgui_init_data :: struct
{
	Window : glfw.WindowHandle,
	Instance : vk.Instance,
	PhysicalDevice : vk.PhysicalDevice,
	Device : vk.Device,
	Queue : vk.Queue,
	QueueFamily : u32,
	MinImageCount : u32,
	ImageCount : u32,
	ColorFormat : vk.Format,
	DepthFormat : vk.Format,
}

foreign import imgui "../build/imgui_bindings.lib"
foreign imgui {
	@(link_name="Init")
	ImGui_Init 		:: proc "c" (InitData : ^imgui_init_data) ---

	@(link_name="NewFrame")
	ImGui_NewFrame	:: proc "c" () ---

	@(link_name="Render")
	ImGui_Render 		:: proc "c" (CommandBuffer : vk.CommandBuffer) ---

	@(link_name="ShowDemoWindow")
	ImGui_ShowDemoWindow :: proc "c" () ---

	@(link_name="Begin")
	ImGui_Begin :: proc "c" (Text : cstring) ---

	@(link_name="End")
	ImGui_End :: proc "c" () ---

	@(link_name="Checkbox")
	ImGui_Checkbox :: proc "c" (Text : cstring, Data : ^bool) ---

	@(link_name="Text")
	ImGui_Text :: proc "c" (Text : cstring) ---

	@(link_name="DragFloat")
	ImGui_DragFloat :: proc "c" (Label : cstring, Value : ^f32, Speed, Min, Max : f32) ---

	@(link_name="Button")
	ImGui_Button :: proc "c" (Text : cstring) -> bool ---
}

