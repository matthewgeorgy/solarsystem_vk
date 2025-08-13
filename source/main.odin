package main

import fmt 		"core:fmt"
import glfw 	"vendor:glfw"
import vk		"vendor:vulkan"
import win32 	"core:sys/windows"
import libc		"core:c/libc"
import stbi 	"vendor:stb/image"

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

foreign import imgui "imgui_bindings.lib"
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

SCR_WIDTH			:: 1024
SCR_HEIGHT			:: 768
FRAMEBUFFER_COUNT 	:: 2

transform :: struct
{
	World, View, Proj : m4,
}

camera :: struct
{
	Pos, Front, Up : v3,
	Speed : f32,
	MouseSens : f64,
}

gCamera := camera {
	Pos = v3{2, 0, 2},
	Front = v3{0, 0, -1},
	Up = v3{0, 1, 0},
	Speed = 0.001,
	MouseSens = 0.1,
}

gImGuiControl := false

push_constant :: struct
{
	VertexBufferID : u32,
	TransformBufferID : u32,
	TextureID : u32,
	SamplerID : u32,
}

main :: proc()
{
	///////////////////////////////////////////////////////////////////////////
	// GLFW Setup

	glfw.Init()

	glfw.WindowHint(glfw.CLIENT_API, glfw.NO_API)
	glfw.WindowHint(glfw.RESIZABLE, glfw.FALSE)

	Window := glfw.CreateWindow(SCR_WIDTH, SCR_HEIGHT, "SolarSystem", nil, nil)

	glfw.SetFramebufferSizeCallback(Window, WindowResizeCallback)
	glfw.SetCursorPosCallback(Window, MouseCallback)
	glfw.SetInputMode(Window, glfw.CURSOR, glfw.CURSOR_DISABLED)

	///////////////////////////////////////////////////////////////////////////
	// Instance
	
	Instance := CreateInstance(Window)

	///////////////////////////////////////////////////////////////////////////
	// Device

	Device := CreateDevice(Instance)

	///////////////////////////////////////////////////////////////////////////
	// Swapchain

	Swapchain := CreateSwapchain(Device, Instance)

	///////////////////////////////////////////////////////////////////////////
	// Shaders

	VsModule := CreateShader(Device.Device, "build/shader_vs.cso")
	FsModule := CreateShader(Device.Device, "build/shader_ps.cso")

	fmt.println(vk.GetDeviceProcAddr)

	vkCmdBeginRendering := vk.GetDeviceProcAddr(Device.Device, "vkCmdBeginRendering")
	vkCmdEndRendering := vk.GetDeviceProcAddr(Device.Device, "vkCmdEndRendering")
	vkGetPhysicalDeviceProperties := vk.GetDeviceProcAddr(Device.Device, "vkGetPhysicalDeviceProperties")

	fmt.println("Loaded vkCmdBeginRendering", vkCmdBeginRendering)
	fmt.println("Loaded vkCmdEndRendering", vkCmdEndRendering)
	fmt.println("Loaded vkGetPhysicalDeviceProperties", vkGetPhysicalDeviceProperties)
	fmt.println("Built-in vkCmdBeginRendering", cast(rawptr)vk.CmdBeginRendering)
	fmt.println("Built-in vkCmdEndRendering", cast(rawptr)vk.CmdEndRendering)
	fmt.println("Built-in vkGetPhysicalDeviceProperties", cast(rawptr)vk.GetPhysicalDeviceProperties)

	///////////////////////////////////////////////////////////////////////////
	// Vertex buffers

	Vertices := [?]f32 {
		-0.5, -0.5,		1.0, 0.0,
		 0.5, -0.5,		0.0, 0.0,
		 0.5,  0.5,		0.0, 1.0,
		-0.5,  0.5,		1.0, 1.0,
	}
	Indices := [?]u32 {
		0, 1, 2,
		2, 3, 0,
	}

	VertexBufferDesc := buffer_desc {
		Size = size_of(Vertices),
		Usage = .DEFAULT,
		BindFlags = {.VERTEX_BUFFER, .SHADER_RESOURCE},
	}

	IndexBufferDesc := buffer_desc {
		Size = size_of(Indices),
		Usage = .DEFAULT,
		BindFlags = {.INDEX_BUFFER},
	}

	VertexBuffer := CreateBuffer(Device, &VertexBufferDesc, &Vertices[0])
	IndexBuffer := CreateBuffer(Device, &IndexBufferDesc, &Indices[0])

	///////////////////////////////////////////////////////////////////////////
	// Textures

	TextureWidth, TextureHeight, NumChannels : i32

	TextureData := stbi.load("assets/glass.png", &TextureWidth, &TextureHeight, &NumChannels, 4)

	TextureDesc := image_desc {
		Width = u32(TextureWidth),
		Height = u32(TextureHeight),
		Format = .R8G8B8A8_UNORM,
		Usage = .DEFAULT,
		BindFlags = {.SHADER_RESOURCE},
	}

	Texture := CreateImage(Device, &TextureDesc, TextureData)

	SamplerDesc := sampler_desc{
		Filter = .LINEAR,
		AddressMode = .REPEAT,
	}

	LinearSampler := CreateSampler(Device, &SamplerDesc)

	///////////////////////////////////////////////////////////////////////////
	// Uniform buffers

	Transform : transform
	TransformBuffers : [FRAMEBUFFER_COUNT]buffer
	TransformBufferDesc := buffer_desc {
		Size = size_of(transform),
		Usage = .UPLOAD,
		BindFlags = {.SHADER_RESOURCE},
	}

	for I in 0..<FRAMEBUFFER_COUNT
	{
		TransformBuffers[I] = CreateBuffer(Device, &TransformBufferDesc)
	}

	///////////////////////////////////////////////////////////////////////////
	// Pipeline

	PipelineDesc := pipeline_desc {
		VS = VsModule,
		FS = FsModule,
		ColorFormat = Swapchain.ColorFormat,
		DepthFormat = Swapchain.DepthFormat,
	}

	Pipeline := CreatePipeline(Device, &PipelineDesc)

	///////////////////////////////////////////////////////////////////////////
	// ImGui

	InitData := imgui_init_data {
		Window = Window,
		Instance = Instance.Instance,
		PhysicalDevice = Device.PhysicalDevice,
		Device = Device.Device,
		Queue = Device.GraphicsQueue,
		QueueFamily = Device.GraphicsFamily,
		MinImageCount = 2,
		ImageCount = FRAMEBUFFER_COUNT,
		ColorFormat = Swapchain.ColorFormat,
		DepthFormat = Swapchain.DepthFormat,
	}

	ImGui_Init(&InitData)

	///////////////////////////////////////////////////////////////////////////
	// Main loop

	Time : f32
	SomeFloat : f32
	SomeBool : bool

	for !glfw.WindowShouldClose(Window)
	{
		glfw.PollEvents()
		ProcessInput(Window)

		CommandBuffer, ImageIndex, FrameIndex := BeginFrame(Device, &Swapchain)

		ImGui_NewFrame()

		ImGui_Begin("Hello")
			ImGui_Text("blah")
			ImGui_DragFloat("SomeFloat", &SomeFloat, 0.01, 0, 10)
			ImGui_Checkbox("SomeBool", &SomeBool)
			if ImGui_Button("Button")
			{
				fmt.println("Pressed")
			}
		ImGui_End()

		// Uniform buffers
		Transform.World = Mat4Rotate(Time, v3{0, 0, 1})
		Transform.View = Mat4LookAtRH(gCamera.Pos, gCamera.Pos + gCamera.Front, gCamera.Up)
		Transform.Proj = Mat4PerspectiveRH(45, f32(SCR_WIDTH) / f32(SCR_HEIGHT), 0.1, 1000.0)
		libc.memcpy(TransformBuffers[FrameIndex].Data, &Transform, size_of(Transform))

		// Command buffer recording goes here
		// ...
		CommandBeginInfo := vk.CommandBufferBeginInfo {sType = .COMMAND_BUFFER_BEGIN_INFO}
		ClearColorValue := vk.ClearColorValue{float32 = {48.0 / 255, 10.0 / 255, 36.0 / 255, 1.0}}
		ClearDepthValue := vk.ClearDepthStencilValue {depth = 1.0, stencil = 0}
		ClearColor := vk.ClearValue{color = ClearColorValue}
		ClearDepth := vk.ClearValue{depthStencil = ClearDepthValue}

		Viewport := vk.Viewport{0, 0, f32(SCR_WIDTH), f32(SCR_HEIGHT), 0, 1}
		Scissor := vk.Rect2D{{0, 0}, {u32(SCR_WIDTH), u32(SCR_HEIGHT)}}

		ColorAttachmentInfo := vk.RenderingAttachmentInfo {
			sType = .RENDERING_ATTACHMENT_INFO,
			imageView = Swapchain.ImageViews[ImageIndex],
			imageLayout = .ATTACHMENT_OPTIMAL,
			loadOp = .CLEAR,
			storeOp = .STORE,
			clearValue = ClearColor,
		}

		DepthAttachmentInfo := vk.RenderingAttachmentInfo {
			sType = .RENDERING_ATTACHMENT_INFO,
			imageView = Swapchain.DepthImageView,
			imageLayout = .ATTACHMENT_OPTIMAL,
			loadOp = .CLEAR,
			storeOp = .STORE,
			clearValue = ClearDepth,
		}

		RenderingInfo := vk.RenderingInfo {
			sType = .RENDERING_INFO,
			layerCount = 1,
			renderArea = Scissor,
			colorAttachmentCount = 1,
			pColorAttachments = &ColorAttachmentInfo,
			pDepthAttachment = &DepthAttachmentInfo,
		}

		WriteBarrier := vk.ImageMemoryBarrier {
			sType = .IMAGE_MEMORY_BARRIER,
			dstAccessMask = {.COLOR_ATTACHMENT_WRITE},
			oldLayout = .UNDEFINED,
			newLayout = .COLOR_ATTACHMENT_OPTIMAL,
			image = Swapchain.Images[ImageIndex],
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
			image = Swapchain.Images[ImageIndex],
			subresourceRange = {
				aspectMask = {.COLOR},
				levelCount = 1,
				layerCount = 1,
			}
		}

		PushConstant := push_constant {
			VertexBufferID = VertexBuffer.BindlessID,
			TransformBufferID = TransformBuffers[FrameIndex].BindlessID,
			TextureID = Texture.BindlessID,
			SamplerID = LinearSampler.BindlessID,
		}

		VK_CHECK(vk.BeginCommandBuffer(CommandBuffer, &CommandBeginInfo))
			vk.CmdPipelineBarrier(CommandBuffer, {.TOP_OF_PIPE}, {.COLOR_ATTACHMENT_OUTPUT}, {}, 0, nil, 0, nil, 1, &WriteBarrier)
			vk.CmdBeginRendering(CommandBuffer, &RenderingInfo)
			vk.CmdBindPipeline(CommandBuffer, .GRAPHICS, Pipeline.Handle)
			vk.CmdSetViewport(CommandBuffer, 0, 1, &Viewport)
			vk.CmdSetScissor(CommandBuffer, 0, 1, &Scissor)
			vk.CmdBindIndexBuffer(CommandBuffer, IndexBuffer.Handle, 0, .UINT32)
			vk.CmdBindDescriptorSets(CommandBuffer, .GRAPHICS, Pipeline.Layout, 0, 1, &Device.GlobalDescriptorSet.Handle, 0, nil)
			vk.CmdPushConstants(CommandBuffer, Pipeline.Layout, Pipeline.PushConstantRange.stageFlags, 0, size_of(push_constant), &PushConstant)
			vk.CmdDrawIndexed(CommandBuffer, len(Indices), 1, 0, 0, 0)

			ImGui_Render(CommandBuffer)

			vk.CmdEndRendering(CommandBuffer)
			vk.CmdPipelineBarrier(CommandBuffer, {.COLOR_ATTACHMENT_OUTPUT}, {.BOTTOM_OF_PIPE}, {}, 0, nil, 0, nil, 1, &ReadBarrier)
		VK_CHECK(vk.EndCommandBuffer(CommandBuffer))


		PresentFrame(Device, Swapchain, CommandBuffer)

		Time += 0.1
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

	if glfw.GetKey(Window, glfw.KEY_Q) != 0
	{
		glfw.SetInputMode(Window, glfw.CURSOR, glfw.CURSOR_NORMAL)
		gImGuiControl = true
	}
	if glfw.GetKey(Window, glfw.KEY_E) != 0
	{
		glfw.SetInputMode(Window, glfw.CURSOR, glfw.CURSOR_DISABLED)
		gImGuiControl = false
	}

	if glfw.GetKey(Window, glfw.KEY_W) != 0
	{
		gCamera.Pos += gCamera.Speed * gCamera.Front
	}
	if glfw.GetKey(Window, glfw.KEY_S) != 0
	{
		gCamera.Pos -= gCamera.Speed * gCamera.Front
	}
	if glfw.GetKey(Window, glfw.KEY_A) != 0
	{
		Dir := Normalize(Cross(gCamera.Front, gCamera.Up))
		gCamera.Pos -= gCamera.Speed * Dir
	}
	if glfw.GetKey(Window, glfw.KEY_D) != 0
	{
		Dir := Normalize(Cross(gCamera.Front, gCamera.Up))
		gCamera.Pos += gCamera.Speed * Dir
	}
}

MouseCallback :: proc "c" (Window : glfw.WindowHandle, XPos, YPos : f64)
{
	@(static) FirstMouse := true
	@(static) LastX := f64(SCR_WIDTH) / 2.0
	@(static) LastY := f64(SCR_HEIGHT) / 2.0
	@(static) Yaw : f64 = -90.0
	@(static) Pitch : f64 = 0.0

	if !gImGuiControl
	{
		if FirstMouse
		{
			LastX = XPos
			LastY = YPos
			FirstMouse = false
		}

		XOffset := XPos - LastX
		YOffset := YPos - LastY
		LastX = XPos
		LastY = YPos

		XOffset *= gCamera.MouseSens
		YOffset *= gCamera.MouseSens

		Yaw += XOffset
		Pitch += YOffset

		if Pitch > 89.9
		{
			Pitch = 89.9
		}
		if Pitch < -89.9
		{
			Pitch = -89.9
		}

		Dir : v3

		Dir.x = Cos(DegsToRads(f32(Yaw))) * Cos(DegsToRads(f32(Pitch)))
		Dir.y = Sin(DegsToRads(f32(Pitch)))
		Dir.z = Sin(DegsToRads(f32(Yaw))) * Cos(DegsToRads(f32(Pitch)))

		gCamera.Front = Normalize(Dir)
	}
	else
	{
		FirstMouse = true
	}
}

