package main

import stbi 	"vendor:stb/image"
import vk		"vendor:vulkan"
import libc		"core:c/libc"

planet :: struct
{
	// Fixed constants
	Distance : f32,
	Radius : f32,
	OrbitalPeriod : f32,
	RotationSpeed : f32,
	TiltAngle : f32,
	TiltAxis : v3, // Computed with TiltAngle

	// Updated per frame
	OrbitalPos : v3,
	RotationAngle : f32,

	// GPU data
	TransformBuffers : [FRAMEBUFFER_COUNT]buffer,
	Texture : image,
}

CreatePlanet :: proc(Device : device,
					 TexturePath : cstring,
				 	 Distance : f32,
				 	 OrbitalPeriod : f32,
				 	 Radius : f32,
				 	 RotationSpeed : f32,
				 	 TiltAngle : f32) -> planet
{
	Planet : planet

	Planet.Distance = Distance
	Planet.Radius = Radius
	Planet.OrbitalPeriod = OrbitalPeriod
	Planet.RotationSpeed = RotationSpeed
	Planet.TiltAngle = TiltAngle
	Planet.TiltAxis = ComputeTiltAxis(-TiltAngle)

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

ComputeTiltAxis :: proc(Angle : f32) -> v3
{
	Axis : v3

	Axis.x = Sin(DegsToRads(Angle))
	Axis.y = Cos(DegsToRads(Angle))
	Axis.z = 0

	return Axis
}

UpdatePlanets :: proc(Planets : []planet, FrameIndex : u32, Time : f32)
{
	for &Planet in Planets
	{
		Transform : transform

		Planet.OrbitalPos.x = Planet.Distance * Sin(Planet.OrbitalPeriod * Time)
		Planet.OrbitalPos.z = 0.8 * Planet.Distance * Cos(Planet.OrbitalPeriod * Time)
		Planet.RotationAngle += 0.1 * Planet.RotationSpeed

		Scale := Mat4Scale(Planet.Radius)
		Align := Mat4Rotate(-90, v3{1, 0, 0})
		Tilt := Mat4Rotate(Planet.TiltAngle, v3{0, 0, 1})
		Translate := Mat4Translate(Planet.OrbitalPos)
		Spin := Mat4Rotate(Planet.RotationAngle, Planet.TiltAxis)

		// TODO(matthew:) This is kinda sucky, gonna have to do separate shaders
		// for the planets and sun, since the latter is a light source, whereas
		// the former need to get lighting. Will strip this out eventually.
		if Planet.Distance != 0
		{
			Transform.World = Translate * Scale * Spin * Tilt * Align
		}
		else
		{
			Transform.World = Align * Translate * Scale
		}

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

