package main

import fmt 		"core:fmt"
import glfw 	"vendor:glfw"
import vk		"vendor:vulkan"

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


