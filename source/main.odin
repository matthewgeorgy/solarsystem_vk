package main

import fmt 		"core:fmt"
import glfw 	"vendor:glfw"
import vk		"vendor:vulkan"
import win32 	"core:sys/windows"
import libc		"core:c/libc"

SCR_WIDTH			:: 1024
SCR_HEIGHT			:: 768
FRAMEBUFFER_COUNT 	:: 2

transform :: struct
{
	World, View, Proj : m4,
}

push_constant :: struct
{
	FrameIndex : u32,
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

	VsModule := CreateShader(Device.Device, "build/vert.spv")
	FsModule := CreateShader(Device.Device, "build/frag.spv")

	///////////////////////////////////////////////////////////////////////////
	// Vertex buffers

	Vertices := [?]f32 {
		-0.5, -0.5,		1.0, 0.0, 0.0,
		 0.5, -0.5,		0.0, 1.0, 0.0,
		 0.5,  0.5,		0.0, 0.0, 1.0,
		-0.5,  0.5,		1.0, 1.0, 1.0,
	}
	Indices := [?]u32 {
		0, 1, 2,
		2, 3, 0,
	}

	VertexBufferDesc := buffer_desc {
		Size = size_of(Vertices),
		Usage = .DEFAULT,
		BindFlags = {.VERTEX_BUFFER},
	}

	IndexBufferDesc := buffer_desc {
		Size = size_of(Indices),
		Usage = .DEFAULT,
		BindFlags = {.INDEX_BUFFER},
	}

	VertexBuffer := CreateBuffer(Device, &VertexBufferDesc, &Vertices[0])
	IndexBuffer := CreateBuffer(Device, &IndexBufferDesc, &Indices[0])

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
	// Bindless descriptors

	BUFFER_BINDING 	:: 0
	BUFFER_COUNT	:: 1024

	// Pool
	PoolSizes := [?]vk.DescriptorPoolSize {
		{
			type = .STORAGE_BUFFER,
			descriptorCount = BUFFER_COUNT,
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
			stageFlags = {.VERTEX, .FRAGMENT, .GEOMETRY, .COMPUTE},
		},
	}

	BindingFlags := vk.DescriptorBindingFlags{.PARTIALLY_BOUND, .UPDATE_AFTER_BIND}
	SetLayoutBindingFlags := vk.DescriptorSetLayoutBindingFlagsCreateInfo {
		sType = .DESCRIPTOR_SET_LAYOUT_BINDING_FLAGS_CREATE_INFO,
		bindingCount = 1,
		pBindingFlags = &BindingFlags,
	}

	// Descriptor set layout
	DescriptorSetLayoutCi := vk.DescriptorSetLayoutCreateInfo {
		sType = .DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
		pNext = &SetLayoutBindingFlags,
		flags = {.UPDATE_AFTER_BIND_POOL},
		bindingCount = len(LayoutBindings),
		pBindings = &LayoutBindings[0],
	}

	DescriptorSetLayout : vk.DescriptorSetLayout
	VK_CHECK(vk.CreateDescriptorSetLayout(Device.Device, &DescriptorSetLayoutCi, nil, &DescriptorSetLayout))

	// Descriptor set
	DescriptorSetCi := vk.DescriptorSetAllocateInfo {
		sType = .DESCRIPTOR_SET_ALLOCATE_INFO,
		descriptorPool = DescriptorPool,
		descriptorSetCount = 1,
		pSetLayouts = &DescriptorSetLayout,
	}

	DescriptorSet : vk.DescriptorSet

	VK_CHECK(vk.AllocateDescriptorSets(Device.Device, &DescriptorSetCi, &DescriptorSet))

	///////////////////////////////////////////////////////////////////////////
	// Uniform buffers

	Transform : transform
	TransformBuffers : [FRAMEBUFFER_COUNT]buffer
	TransformBufferDesc := buffer_desc {
		Size = size_of(transform),
		Usage = .UPLOAD,
		BindFlags = {.STORAGE_BUFFER},
	}

	ResourceID : u32 = 0

	for I in 0..<FRAMEBUFFER_COUNT
	{
		TransformBuffers[I] = CreateBuffer(Device, &TransformBufferDesc)

		BufferInfo := vk.DescriptorBufferInfo {
			buffer = TransformBuffers[I].Handle,
			offset = 0,
			range = size_of(transform),
		}

		DescriptorWrite := vk.WriteDescriptorSet {
			sType = .WRITE_DESCRIPTOR_SET,
			dstSet = DescriptorSet,
			dstBinding = 0,
			dstArrayElement = ResourceID,
			descriptorCount = 1,
			descriptorType = .STORAGE_BUFFER,
			pBufferInfo = &BufferInfo
		}

		vk.UpdateDescriptorSets(Device.Device, 1, &DescriptorWrite, 0, nil)

		ResourceID += 1
	}

	///////////////////////////////////////////////////////////////////////////
	// Pipeline layout

	DescriptorSetLayouts := [?]vk.DescriptorSetLayout {
		DescriptorSetLayout,
	}

	PushConstantRange := vk.PushConstantRange {
		offset = 0,
		size = 128,	
		stageFlags = {.VERTEX, .FRAGMENT, .GEOMETRY, .COMPUTE},
	}

	PipelineLayoutCi := vk.PipelineLayoutCreateInfo {
		sType = .PIPELINE_LAYOUT_CREATE_INFO,
		setLayoutCount = len(DescriptorSetLayouts),
		pSetLayouts = &DescriptorSetLayouts[0],
		pushConstantRangeCount = 1,
		pPushConstantRanges = &PushConstantRange,
	}

	PipelineLayout : vk.PipelineLayout

	VK_CHECK(vk.CreatePipelineLayout(Device.Device, &PipelineLayoutCi, nil, &PipelineLayout))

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
		pColorAttachmentFormats = &Swapchain.ColorFormat,
		depthAttachmentFormat = Swapchain.DepthFormat,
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

	VK_CHECK(vk.CreateGraphicsPipelines(Device.Device, 0, 1, &PipelineCi, nil, &Pipeline))

	///////////////////////////////////////////////////////////////////////////
	// Command buffers

	CommandBuffers : [FRAMEBUFFER_COUNT]vk.CommandBuffer

	CommandBufferAi := vk.CommandBufferAllocateInfo {
		sType = .COMMAND_BUFFER_ALLOCATE_INFO,
		commandPool = Device.CommandPool,
		level = .PRIMARY,
		commandBufferCount = FRAMEBUFFER_COUNT,
	}

	VK_CHECK(vk.AllocateCommandBuffers(Device.Device, &CommandBufferAi, &CommandBuffers[0]))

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
		VK_CHECK(vk.CreateSemaphore(Device.Device, &SemaphoreCi, nil, &AcquireSemaphores[I]))
		VK_CHECK(vk.CreateSemaphore(Device.Device, &SemaphoreCi, nil, &ReleaseSemaphores[I]))
		VK_CHECK(vk.CreateFence(Device.Device, &FenceCi, nil, &Fences[I]))
	}

	///////////////////////////////////////////////////////////////////////////
	// Main loop

	ImageIndex : u32
	FrameIndex : u32
	Time : f32

	for !glfw.WindowShouldClose(Window)
	{
		glfw.PollEvents()
		ProcessInput(Window)

		CommandBuffer := CommandBuffers[FrameIndex]
		AcquireSemaphore := AcquireSemaphores[FrameIndex]
		ReleaseSemaphore := ReleaseSemaphores[FrameIndex]
		Fence := Fences[FrameIndex]

		vk.WaitForFences(Device.Device, 1, &Fence, true, max(u64))
		vk.ResetFences(Device.Device, 1, &Fence)

		vk.AcquireNextImageKHR(Device.Device, Swapchain.Swapchain, max(u64), AcquireSemaphore, {}, &ImageIndex)
		vk.ResetCommandBuffer(CommandBuffer, {})

		// Uniform buffers
		Transform.World = Mat4Rotate(Time, v3{0, 0, 1})
		Transform.View = Mat4LookAtRH(v3{2, 2, 2}, v3{0, 0, 0}, v3{0, 1, 0})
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
			FrameIndex = FrameIndex,
		}

		Offsets := [1]vk.DeviceSize{}
		VK_CHECK(vk.BeginCommandBuffer(CommandBuffer, &CommandBeginInfo))
			vk.CmdPipelineBarrier(CommandBuffer, {.TOP_OF_PIPE}, {.COLOR_ATTACHMENT_OUTPUT}, {}, 0, nil, 0, nil, 1, &WriteBarrier)
			vk.CmdBeginRendering(CommandBuffer, &RenderingInfo)
			vk.CmdBindPipeline(CommandBuffer, .GRAPHICS, Pipeline)
			vk.CmdSetViewport(CommandBuffer, 0, 1, &Viewport)
			vk.CmdSetScissor(CommandBuffer, 0, 1, &Scissor)
			vk.CmdBindVertexBuffers(CommandBuffer, 0, 1, &VertexBuffer.Handle, &Offsets[0])
			vk.CmdBindIndexBuffer(CommandBuffer, IndexBuffer.Handle, 0, .UINT32)
			vk.CmdBindDescriptorSets(CommandBuffer, .GRAPHICS, PipelineLayout, 0, 1, &DescriptorSet, 0, nil)
			vk.CmdPushConstants(CommandBuffer, PipelineLayout, PushConstantRange.stageFlags, 0, size_of(push_constant), &PushConstant)
			vk.CmdDrawIndexed(CommandBuffer, len(Indices), 1, 0, 0, 0)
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

		VK_CHECK(vk.QueueSubmit(Device.GraphicsQueue, 1, &SubmitInfo, Fence))

		PresentInfo := vk.PresentInfoKHR{
			sType = .PRESENT_INFO_KHR,
			swapchainCount = 1,
			pSwapchains = &Swapchain.Swapchain,
			pImageIndices = &ImageIndex,
			waitSemaphoreCount = 1,
			pWaitSemaphores = &ReleaseSemaphore,
		}

		vk.QueuePresentKHR(Device.PresentQueue, &PresentInfo)

		FrameIndex = (FrameIndex + 1) % FRAMEBUFFER_COUNT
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
}

