/*
	TODO(matthew):
	- ImGui simulation controls
	- Shaders:
		- Sun (skip lighting computation)
*/

package main

import fmt 		"core:fmt"
import glfw 	"vendor:glfw"
import vk		"vendor:vulkan"
import win32 	"core:sys/windows"
import libc		"core:c/libc"
import stbi 	"vendor:stb/image"

SCR_WIDTH			:: 1600
SCR_HEIGHT			:: 900
FRAMEBUFFER_COUNT 	:: 2

camera :: struct
{
	Pos, Front, Up : v3,
	Speed : f32,
	MouseSens : f32,
}

planet_push_constant :: struct
{
	ViewProj : m4,
	VertexBufferID : u32,
	TransformBufferID : u32,
	TextureID : u32,
	SamplerID : u32,
}

skybox_push_constant :: struct
{
	ViewProj : m4,
	VertexBufferID : u32,
	TextureID : u32,
	SamplerID : u32,
}

rock_push_constant :: struct
{
	ViewProj : m4,
	BaseTranslation : v4,
	RockColor : v4,
	VertexBufferID : u32,
	InstanceTransformBufferID : u32,
	PlanetTransformBufferID : u32,
}

simulation_controls :: struct
{
	SimulationRunning : bool,
	OrbitSpeedFactor : f32,
	CurrentTime : f32,
}

// Globals

gCamera := camera {
	Pos = v3{-130, 35, 110},
	Front = v3{0.9, -0.2, -0.35},
	Up = v3{0, 1, 0},
	Speed = 20,
	MouseSens = 0.1,
}

gImGuiControl := false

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
	// Vulkan setup
	
	Instance := CreateInstance(Window)
	Device := CreateDevice(Instance)
	Swapchain := CreateSwapchain(Device, Instance)
	stbi.set_flip_vertically_on_load(1)

	///////////////////////////////////////////////////////////////////////////
	// Shaders

	PlanetVS := CreateShader(Device.Device, "build/planet_vs.cso")
	PlanetFS := CreateShader(Device.Device, "build/planet_ps.cso")
	SkyboxVS := CreateShader(Device.Device, "build/skybox_vs.cso")
	SkyboxFS := CreateShader(Device.Device, "build/skybox_ps.cso")
	RockVS := CreateShader(Device.Device, "build/rock_vs.cso")
	RockFS := CreateShader(Device.Device, "build/rock_ps.cso")

	///////////////////////////////////////////////////////////////////////////
	// Vertex buffers

	SphereVertices, SphereIndices := GenerateSphereData()

	VertexBufferDesc := buffer_desc {
		Size = vk.DeviceSize(len(SphereVertices) * size_of(f32)),
		Usage = .DEFAULT,
		BindFlags = {.VERTEX_BUFFER, .SHADER_RESOURCE},
	}

	IndexBufferDesc := buffer_desc {
		Size = vk.DeviceSize(len(SphereIndices) * size_of(u32)),
		Usage = .DEFAULT,
		BindFlags = {.INDEX_BUFFER},
	}

	SphereVertexBuffer := CreateBuffer(Device, &VertexBufferDesc, &SphereVertices[0])
	SphereIndexBuffer := CreateBuffer(Device, &IndexBufferDesc, &SphereIndices[0])

	///////////////////////////////////////////////////////////////////////////
	// Skybox & cubemap
	
	SkyboxTexture := CreateCubemap(Device, "assets/space3.jpg")

	SkyboxVertices := [?]f32 {
        -1000.0, -1000.0, -1000.0,
        -1000.0,  1000.0, -1000.0,
         1000.0, -1000.0, -1000.0,
         1000.0,  1000.0, -1000.0,
         1000.0, -1000.0,  1000.0,
         1000.0,  1000.0,  1000.0,
        -1000.0, -1000.0,  1000.0,
        -1000.0,  1000.0,  1000.0,
    }

	SkyboxIndices := [?]u32 {
        0, 1, 2,
        2, 1, 3,
        2, 3, 4, 
        4, 3, 5,
        4, 5, 6,
        6, 5, 7,
        6, 7, 0,
        0, 7, 1,
        6, 0, 2,
        2, 4, 6,
        7, 5, 3,
        7, 3, 1
    };

	SkyboxVertexBufferDesc := buffer_desc {
		Size = size_of(SkyboxVertices),
		Usage = .DEFAULT,
		BindFlags = {.VERTEX_BUFFER, .SHADER_RESOURCE},
	}

	SkyboxIndexBufferDesc := buffer_desc {
		Size = size_of(SkyboxIndices),
		Usage = .DEFAULT,
		BindFlags = {.INDEX_BUFFER},
	}

	SkyboxVertexBuffer := CreateBuffer(Device, &SkyboxVertexBufferDesc, &SkyboxVertices[0])
	SkyboxIndexBuffer := CreateBuffer(Device, &SkyboxIndexBufferDesc, &SkyboxIndices[0])

	///////////////////////////////////////////////////////////////////////////
	// Rocks

	RockMesh := LoadMesh("assets/rock/rock.obj")

	RockVertexBufferDesc := buffer_desc {
		Size = size_of(mesh_vertex) * vk.DeviceSize(len(RockMesh.Vertices)),
		Usage = .DEFAULT,
		BindFlags = {.VERTEX_BUFFER, .SHADER_RESOURCE},
	}

	RockVertexBuffer := CreateBuffer(Device, &RockVertexBufferDesc, &RockMesh.Vertices[0])

	///////////////////////////////////////////////////////////////////////////
	// Asteroid belt

	ASTEROID_BELT_COUNT :: 3000
	SATURN_ROCK_COUNT :: 64000

	AsteroidBeltMatrixBuffer : buffer
	SaturnRingMatrixBuffer : buffer

	libc.srand(cast(u32)glfw.GetTime())
	Radius : f32 = 77.5
	Offset : f32 = 2.5

	AsteroidBeltMatrices := GenerateRingMatrices(77.5, 2.5, 20, 100.0, ASTEROID_BELT_COUNT)
	SaturnRingMatrices := GenerateRingMatrices(13.5, 2.75, 10, 250.0, SATURN_ROCK_COUNT)

	{
		Desc := buffer_desc {
			Size = size_of(m4) * ASTEROID_BELT_COUNT,
			Usage = .DEFAULT,
			BindFlags = {.VERTEX_BUFFER, .SHADER_RESOURCE},
		}

		AsteroidBeltMatrixBuffer = CreateBuffer(Device, &Desc, &AsteroidBeltMatrices[0])
	}

	{
		Desc := buffer_desc {
			Size = size_of(m4) * SATURN_ROCK_COUNT,
			Usage = .DEFAULT,
			BindFlags = {.VERTEX_BUFFER, .SHADER_RESOURCE},
		}

		SaturnRingMatrixBuffer = CreateBuffer(Device, &Desc, &SaturnRingMatrices[0])
	}


	///////////////////////////////////////////////////////////////////////////
	// Sampler

	SamplerDesc := sampler_desc{
		Filter = .LINEAR,
		AddressMode = .REPEAT,
	}

	LinearSampler := CreateSampler(Device, &SamplerDesc)

	///////////////////////////////////////////////////////////////////////////
	// Pipeline

	PipelineDesc := pipeline_desc {
		VS = PlanetVS,
		FS = PlanetFS,
		ColorFormat = Swapchain.ColorFormat,
		DepthFormat = Swapchain.DepthFormat,
	}

	PlanetPipeline := CreatePipeline(Device, &PipelineDesc)

	PipelineDesc.VS = SkyboxVS
	PipelineDesc.FS = SkyboxFS

	SkyboxPipeline := CreatePipeline(Device, &PipelineDesc)

	PipelineDesc.VS = RockVS
	PipelineDesc.FS = RockFS

	RockPipeline := CreatePipeline(Device, &PipelineDesc)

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
	// Planets

	Planets : [10]planet

	Planets[0] = CreatePlanet(Device, "assets/sun.jpg", SUN_DATA)
	Planets[1] = CreatePlanet(Device, "assets/mercury.jpg", MERCURY_DATA)
	Planets[2] = CreatePlanet(Device, "assets/venus.jpg", VENUS_DATA)
	Planets[3] = CreatePlanet(Device, "assets/earth.jpg", EARTH_DATA)
	Planets[4] = CreatePlanet(Device, "assets/mars.jpg", MARS_DATA)
	Planets[5] = CreatePlanet(Device, "assets/jupiter.jpg", JUPITER_DATA)
	Planets[6] = CreatePlanet(Device, "assets/saturn.jpg", SATURN_DATA)
	Planets[7] = CreatePlanet(Device, "assets/uranus.jpg", URANUS_DATA)
	Planets[8] = CreatePlanet(Device, "assets/neptune.jpg", NEPTUNE_DATA)
	Planets[9] = CreatePlanet(Device, "assets/pluto.jpg", PLUTO_DATA)

	///////////////////////////////////////////////////////////////////////////
	// Sim controls

	SimulationControls := simulation_controls {
		SimulationRunning = false,
		OrbitSpeedFactor = 0.1,
		CurrentTime = 0,
	}

	///////////////////////////////////////////////////////////////////////////
	// Timers

	StartTime, EndTime, Frequency : win32.LARGE_INTEGER
	UpdateTitle : win32.LARGE_INTEGER
	TicksPerMillisecond : f32
	FrameCount : u32
	WindowTitle : [256]u8

	win32.QueryPerformanceFrequency(&Frequency)
	win32.QueryPerformanceCounter(&StartTime)

	UpdateTitle = StartTime + Frequency / 2
	TicksPerMillisecond = f32(Frequency) / 1000.0

	///////////////////////////////////////////////////////////////////////////
	// Main loop

	View, Proj : m4
	CurrentFrame, LastFrame : f32
	DeltaTime : f32

	for !glfw.WindowShouldClose(Window)
	{
		CurrentFrame = f32(glfw.GetTime())
		DeltaTime = CurrentFrame - LastFrame
		LastFrame = CurrentFrame

		glfw.PollEvents()
		ProcessInput(Window, DeltaTime)

		if SimulationControls.SimulationRunning
		{
			SimulationControls.CurrentTime += SimulationControls.OrbitSpeedFactor
		}

		View = Mat4LookAtRH(gCamera.Pos, gCamera.Pos + gCamera.Front, gCamera.Up)
		Proj = Mat4PerspectiveRH(45.0, f32(SCR_WIDTH) / f32(SCR_HEIGHT), 0.1, 1000.0)

		CommandBuffer, ImageIndex, FrameIndex := BeginFrame(Device, &Swapchain)

		ImGui_NewFrame()

		ImGui_Begin("Planet Renders")
			ImGui_Checkbox("Mercury", &Planets[MERCURY_INDEX].ShouldRender)
			ImGui_Checkbox("Venus", &Planets[VENUS_INDEX].ShouldRender)
			ImGui_Checkbox("Earth", &Planets[EARTH_INDEX].ShouldRender)
			ImGui_Checkbox("Mars", &Planets[MARS_INDEX].ShouldRender)
			ImGui_Checkbox("Jupiter", &Planets[JUPITER_INDEX].ShouldRender)
			ImGui_Checkbox("Saturn", &Planets[SATURN_INDEX].ShouldRender)
			ImGui_Checkbox("Uranus", &Planets[URANUS_INDEX].ShouldRender)
			ImGui_Checkbox("Neptune", &Planets[NEPTUNE_INDEX].ShouldRender)
			ImGui_Checkbox("Pluto", &Planets[PLUTO_INDEX].ShouldRender)
		ImGui_End()

		ImGui_Begin("Time / Speed")
			ImGui_DragFloat("Orbital speed", &SimulationControls.OrbitSpeedFactor, 0.001, 0, 1)
			if ImGui_Button("Play/Pause")
			{
				SimulationControls.SimulationRunning = !SimulationControls.SimulationRunning
			}
		ImGui_End()

		ImGui_Begin("Camera")
			ImGui_DragFloat("Camera speed", &gCamera.Speed, 1, 10, 100)
			ImGui_DragFloat("Mouse sensitivity", &gCamera.MouseSens, 0.001, 0, 1)
		ImGui_End()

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

		VK_CHECK(vk.BeginCommandBuffer(CommandBuffer, &CommandBeginInfo))
			vk.CmdPipelineBarrier(CommandBuffer, {.TOP_OF_PIPE}, {.COLOR_ATTACHMENT_OUTPUT}, {}, 0, nil, 0, nil, 1, &WriteBarrier)
			vk.CmdBeginRendering(CommandBuffer, &RenderingInfo)
			vk.CmdSetViewport(CommandBuffer, 0, 1, &Viewport)
			vk.CmdSetScissor(CommandBuffer, 0, 1, &Scissor)
			vk.CmdBindDescriptorSets(CommandBuffer, .GRAPHICS, PlanetPipeline.Layout, 0, 1, &Device.GlobalDescriptorSet.Handle, 0, nil)

			// Planets
			vk.CmdBindPipeline(CommandBuffer, .GRAPHICS, PlanetPipeline.Handle)
			UpdatePlanets(Planets[:], FrameIndex, SimulationControls)
			RenderPlanets(CommandBuffer, SphereVertexBuffer, SphereIndexBuffer, FrameIndex, Planets[:], PlanetPipeline, Proj * View)

			// Asteroid belt
			RockPushConstant := rock_push_constant {
				VertexBufferID = RockVertexBuffer.BindlessID,
				InstanceTransformBufferID = AsteroidBeltMatrixBuffer.BindlessID,
				PlanetTransformBufferID = Planets[SUN_INDEX].TransformBuffers[FrameIndex].BindlessID,
				ViewProj = Proj * View,
				BaseTranslation = v4{},
				RockColor = v4{0.55, 0.55, 0.55, 0},
			}

			vk.CmdBindPipeline(CommandBuffer, .GRAPHICS, RockPipeline.Handle)
			vk.CmdPushConstants(CommandBuffer, RockPipeline.Layout, RockPipeline.PushConstantRange.stageFlags, 0, size_of(rock_push_constant), &RockPushConstant)
			vk.CmdDraw(CommandBuffer, cast(u32)len(RockMesh.Vertices), ASTEROID_BELT_COUNT, 0, 0)

			// Saturn rings
			if Planets[SATURN_INDEX].ShouldRender
			{
				RockPushConstant.BaseTranslation.xyz = GetPlanetPos(Planets[:], SATURN_INDEX)
				RockPushConstant.InstanceTransformBufferID = SaturnRingMatrixBuffer.BindlessID
				RockPushConstant.PlanetTransformBufferID = Planets[SATURN_INDEX].TransformBuffers[FrameIndex].BindlessID
				RockPushConstant.RockColor.xyz = v3{0.49, 0.46, 0.36}
				vk.CmdBindPipeline(CommandBuffer, .GRAPHICS, RockPipeline.Handle)
				vk.CmdPushConstants(CommandBuffer, RockPipeline.Layout, RockPipeline.PushConstantRange.stageFlags, 0, size_of(rock_push_constant), &RockPushConstant)
				vk.CmdDraw(CommandBuffer, cast(u32)len(RockMesh.Vertices), SATURN_ROCK_COUNT, 0, 0)
			}

			// Skybox
			View[0, 3] = 0
			View[1, 3] = 0
			View[2, 3] = 0

			SkyboxPushConstant := skybox_push_constant {
				VertexBufferID = SkyboxVertexBuffer.BindlessID,
				TextureID = SkyboxTexture.BindlessID,
				SamplerID = LinearSampler.BindlessID,
				ViewProj = Proj * View,
			}

			vk.CmdBindPipeline(CommandBuffer, .GRAPHICS, SkyboxPipeline.Handle)
			vk.CmdPushConstants(CommandBuffer, SkyboxPipeline.Layout, SkyboxPipeline.PushConstantRange.stageFlags, 0, size_of(skybox_push_constant), &SkyboxPushConstant)
			vk.CmdBindIndexBuffer(CommandBuffer, SkyboxIndexBuffer.Handle, 0, .UINT32)
			vk.CmdDrawIndexed(CommandBuffer, 36, 1, 0, 0, 0)

			ImGui_Render(CommandBuffer)

			vk.CmdEndRendering(CommandBuffer)
			vk.CmdPipelineBarrier(CommandBuffer, {.COLOR_ATTACHMENT_OUTPUT}, {.BOTTOM_OF_PIPE}, {}, 0, nil, 0, nil, 1, &ReadBarrier)
		VK_CHECK(vk.EndCommandBuffer(CommandBuffer))

		// FPS
		FrameCount += 1
		EndTime : win32.LARGE_INTEGER
		win32.QueryPerformanceCounter(&EndTime)

		if EndTime >= UpdateTitle
		{
			TotalTime := EndTime - StartTime

			UpdateTitle = EndTime + Frequency / 2
			StartTime = EndTime

			MillisecondsPerFrame : f32 = f32(TotalTime) / (f32(FrameCount) * TicksPerMillisecond)
			FrameCount = 0

			libc.snprintf(&WindowTitle[0], len(WindowTitle), "SolarSystem --- %f ms / frame", MillisecondsPerFrame)
			
			glfw.SetWindowTitle(Window, cstring(&WindowTitle[0]))
		}

		PresentFrame(Device, Swapchain, CommandBuffer)
	}
}

WindowResizeCallback :: proc "c" (Window : glfw.WindowHandle, Width, Height : i32)
{
}

ProcessInput :: proc(Window : glfw.WindowHandle, DeltaTime : f32)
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
		gCamera.Pos += DeltaTime * gCamera.Speed * gCamera.Front
	}
	if glfw.GetKey(Window, glfw.KEY_S) != 0
	{
		gCamera.Pos -= DeltaTime * gCamera.Speed * gCamera.Front
	}
	if glfw.GetKey(Window, glfw.KEY_A) != 0
	{
		Dir := Normalize(Cross(gCamera.Front, gCamera.Up))
		gCamera.Pos -= DeltaTime * gCamera.Speed * Dir
	}
	if glfw.GetKey(Window, glfw.KEY_D) != 0
	{
		Dir := Normalize(Cross(gCamera.Front, gCamera.Up))
		gCamera.Pos += DeltaTime * gCamera.Speed * Dir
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

		XOffset *= f64(gCamera.MouseSens)
		YOffset *= f64(gCamera.MouseSens)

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

GenerateSphereData :: proc() -> ([dynamic]f32, [dynamic]u32)
{
	Vertices : [dynamic]f32
	Indices : [dynamic]u32

    SectorCount : int = 36
	StackCount : int = 18
	SectorStep : f32 = (2 * PI) / f32(SectorCount)
    StackStep : f32 = PI / f32(StackCount)

    for I := 0; I <= StackCount; I += 1
    {
		StackAngle := (PI / 2) - (f32(I) * StackStep)
        xy := Cos(StackAngle)
        z := Sin(StackAngle)

        for J := 0; J <= SectorCount; J += 1
        {
			SectorAngle := f32(J) * SectorStep

            // Vertex coords
            x := xy * Cos(SectorAngle)
            y := xy * Sin(SectorAngle)
            append(&Vertices, x)
            append(&Vertices, y)
            append(&Vertices, z)

            // Tex coords
            s := cast(f32)J / f32(SectorCount)
            t := cast(f32)I / f32(StackCount)
            append(&Vertices, s)
            append(&Vertices, t)

            // Normals
            append(&Vertices, x)
            append(&Vertices, y)
            append(&Vertices, z)
        }
    }

    for I := 0; I < StackCount; I += 1
    {
		k1 : u32 = u32(I * (SectorCount + 1))
        k2 : u32 = k1 + u32(SectorCount + 1)

        for J := 0; J < SectorCount; J += 1
        {
            if I != 0
            {
                append(&Indices, u32(k1))
                append(&Indices, u32(k2))
                append(&Indices, u32(k1 + 1))
            }
            if I != (StackCount - 1)
            {
                append(&Indices, u32(k1 + 1))
                append(&Indices, u32(k2))
                append(&Indices, u32(k2 + 1))
            }

			k1 += 1
			k2 += 1
        }
    }

	return Vertices, Indices
}

GenerateRingMatrices :: proc(Radius, Offset: f32, ScaleMod : i32, ScaleDivisor : f32, Count : int) -> []m4
{
	Matrices := make([]m4, Count)

	for I := 0; I < Count; I += 1
	{
		// Translation
		Angle := f32(I) / f32(Count) * 360.0
		Disp := f32(libc.rand() % i32(2 * Offset * 100)) / 100.0 - Offset
		MatX := Sin(Angle) * Radius + Disp

		Disp = f32(libc.rand() % i32(2 * Offset * 100)) / 100.0 - Offset
		MatY := Disp * 0.4

		Disp = f32(libc.rand() % i32(2 * Offset * 100)) / 100.0 - Offset
		MatZ := Cos(Angle) * Radius + Disp

		Translate := Mat4Translate(v3{MatX, MatY, MatZ})

		// Scale
		ScaleValue := f32(libc.rand() % ScaleMod) / ScaleDivisor
		Scale := Mat4Scale(ScaleValue)

		// Rotation
		RotationAngle := f32(libc.rand() % 360)
		Rotate := Mat4Rotate(RotationAngle, v3{0.4, 0.6, 0.8})

		Matrices[I] = Translate * Scale * Rotate
	}

	return Matrices
}

