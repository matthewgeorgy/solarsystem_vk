package main

import stbi 	"vendor:stb/image"
import vk		"vendor:vulkan"
import libc		"core:c/libc"

planet :: struct
{
	Distance : f32,
	Radius : f32,

	// GPU data
	TransformBuffers : [FRAMEBUFFER_COUNT]buffer,
	Texture : image,
}

CreatePlanet :: proc(Device : device,
					 TexturePath : cstring,
				 	 Distance : f32,
				 	 Radius : f32,) -> planet
{
	Planet : planet

	Planet.Distance = Distance
	Planet.Radius = Radius

	TransformBufferDesc := buffer_desc {
		Size = size_of(transform),
		Usage = .UPLOAD,
		BindFlags = {.SHADER_RESOURCE},
	}

	for I in 0..<len(Planet.TransformBuffers)
	{
		Planet.TransformBuffers[I] = CreateBuffer(Device, &TransformBufferDesc)
	}

	TextureWidth, TextureHeight, NumChannels : i32

	TextureData := stbi.load(TexturePath, &TextureWidth, &TextureHeight, &NumChannels, 4)

	TextureDesc := image_desc {
		Width = u32(TextureWidth),
		Height = u32(TextureHeight),
		Format = .R8G8B8A8_UNORM,
		Usage = .DEFAULT,
		BindFlags = {.SHADER_RESOURCE},
	}

	Planet.Texture = CreateImage(Device, &TextureDesc, TextureData)

	return Planet
}

UpdatePlanets :: proc(Planets : []planet, FrameIndex : u32)
{
	for Planet in Planets
	{
		Transform : transform

		Transform.World = Mat4Scale(Planet.Radius) * Mat4Translate(v3{Planet.Distance, 0, 0})
		Transform.View = Mat4LookAtRH(gCamera.Pos, gCamera.Pos + gCamera.Front, gCamera.Up)
		Transform.Proj = Mat4PerspectiveRH(45.0, f32(SCR_WIDTH) / f32(SCR_HEIGHT), 0.1, 1000.0)

		libc.memcpy(Planet.TransformBuffers[FrameIndex].Data, &Transform, size_of(transform))
	}
}

RenderPlanets :: proc(CommandBuffer : vk.CommandBuffer, VertexBuffer, IndexBuffer : buffer, FrameIndex : u32, Planets : []planet, Pipeline : pipeline)
{
	vk.CmdBindIndexBuffer(CommandBuffer, IndexBuffer.Handle, 0, .UINT32)

	for Planet in Planets
	{
		PushConstant := push_constant {
			VertexBufferID = VertexBuffer.BindlessID,
			TransformBufferID = Planet.TransformBuffers[FrameIndex].BindlessID,
			TextureID = Planet.Texture.BindlessID,
			SamplerID = 1,
		}

		vk.CmdPushConstants(CommandBuffer, Pipeline.Layout, Pipeline.PushConstantRange.stageFlags, 0, size_of(push_constant), &PushConstant)

		vk.CmdDrawIndexed(CommandBuffer, u32(IndexBuffer.Size / 4), 1, 0, 0, 0)
	}
}

