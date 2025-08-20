package main

import stbi 	"vendor:stb/image"
import vk		"vendor:vulkan"
import libc		"core:c/libc"

planet_data :: struct
{
	Distance : f32,
	OrbitalPeriod : f32,
	Radius : f32,
	RotationSpeed : f32,
	TiltAngle : f32,
}

planet_index :: enum
{
	SUN,
	MERCURY,
	VENUS,
	EARTH,
	MARS,
	JUPITER,
	SATURN,
	URANUS,
	NEPTUNE,
	PLUTO,

	COUNT,
}

planet :: struct
{
	// Fixed constants
	using Data : planet_data,
	TiltAxis : v3, // Computed with TiltAngle

	// Updated per frame
	OrbitalPos : v3,
	RotationAngle : f32,
	ShouldRender : bool,

	// GPU data
	TransformBuffers : [FRAMEBUFFER_COUNT]buffer,
	Texture : image,
}

planet_transform :: struct
{
	Scale : m4,
	Align : m4,
	Tilt : m4,
	Translate : m4,
	Spin : m4,
}

CreatePlanet :: proc(Device : device,
					 TexturePath : cstring,
					 PlanetData : planet_data) -> planet
{
	Planet : planet

	Planet.Data = PlanetData
	Planet.TiltAxis = ComputeTiltAxis(-Planet.TiltAngle)
	Planet.ShouldRender = true

	TransformBufferDesc := buffer_desc {
		Size = size_of(planet_transform),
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

	stbi.image_free(TextureData)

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

UpdatePlanets :: proc(Planets : []planet, FrameIndex : u32, SimulationControls : simulation_controls)
{
	Time := SimulationControls.CurrentTime

	for &Planet in Planets
	{
		Transform : planet_transform

		Planet.OrbitalPos.x = Planet.Distance * Sin(Planet.OrbitalPeriod * Time)
		Planet.OrbitalPos.z = 0.8 * Planet.Distance * Cos(Planet.OrbitalPeriod * Time)
		Planet.RotationAngle += 0.1 * Planet.RotationSpeed

		Transform.Scale = Mat4Scale(Planet.Radius)
		Transform.Align = Mat4Rotate(-90, v3{1, 0, 0})
		Transform.Tilt = Mat4Rotate(Planet.TiltAngle, v3{0, 0, 1})
		Transform.Translate = Mat4Translate(Planet.OrbitalPos)
		Transform.Spin = Mat4Rotate(Planet.RotationAngle, Planet.TiltAxis)

		libc.memcpy(Planet.TransformBuffers[FrameIndex].Data, &Transform, size_of(planet_transform))
	}
}

RenderPlanets :: proc(CommandBuffer : vk.CommandBuffer, VertexBuffer, IndexBuffer : buffer, FrameIndex : u32, Planets : []planet, Pipeline : pipeline, ViewProj : m4)
{
	vk.CmdBindIndexBuffer(CommandBuffer, IndexBuffer.Handle, 0, .UINT32)

	for Planet, Idx in Planets
	{
		if Planet.ShouldRender
		{
			PushConstant := planet_push_constant {
				VertexBufferID = VertexBuffer.BindlessID,
				TransformBufferID = Planet.TransformBuffers[FrameIndex].BindlessID,
				TextureID = Planet.Texture.BindlessID,
				SamplerID = 1,
				ViewProj = ViewProj,
				IsSun = Idx == int(planet_index.SUN),
			}

			vk.CmdPushConstants(CommandBuffer, Pipeline.Layout, Pipeline.PushConstantRange.stageFlags, 0, size_of(planet_push_constant), &PushConstant)

			vk.CmdDrawIndexed(CommandBuffer, u32(IndexBuffer.Size / 4), 1, 0, 0, 0)
		}
	}
}

GetPlanetPos :: proc(Planets : []planet, Index : planet_index) -> v3
{
	return Planets[Index].OrbitalPos
}

CreatePlanets :: proc(Device : device) -> []planet
{
	Planets := make([]planet, planet_index.COUNT)

	Planets[planet_index.SUN] = CreatePlanet(Device, "assets/sun.jpg", SUN_DATA)
	Planets[planet_index.MERCURY] = CreatePlanet(Device, "assets/mercury.jpg", MERCURY_DATA)
	Planets[planet_index.VENUS] = CreatePlanet(Device, "assets/venus.jpg", VENUS_DATA)
	Planets[planet_index.EARTH] = CreatePlanet(Device, "assets/earth.jpg", EARTH_DATA)
	Planets[planet_index.MARS] = CreatePlanet(Device, "assets/mars.jpg", MARS_DATA)
	Planets[planet_index.JUPITER] = CreatePlanet(Device, "assets/jupiter.jpg", JUPITER_DATA)
	Planets[planet_index.SATURN] = CreatePlanet(Device, "assets/saturn.jpg", SATURN_DATA)
	Planets[planet_index.URANUS] = CreatePlanet(Device, "assets/uranus.jpg", URANUS_DATA)
	Planets[planet_index.NEPTUNE] = CreatePlanet(Device, "assets/neptune.jpg", NEPTUNE_DATA)
	Planets[planet_index.PLUTO] = CreatePlanet(Device, "assets/pluto.jpg", PLUTO_DATA)

	return Planets
}

SUN_DATA :: planet_data{0, 0, 20, 0, 0}
MERCURY_DATA :: planet_data{30, 1, 1, 0.0171, 0}
VENUS_DATA :: planet_data{42, 0.39, 2.85, 0.0041, -177.4}
EARTH_DATA :: planet_data{55, 0.24, 3, 1, -23}
MARS_DATA :: planet_data{68, 0.13, 1.5, 0.9756, -25.2}
JUPITER_DATA :: planet_data{125, 0.02, 11, 2.42, -3.1}
SATURN_DATA :: planet_data{165, 0.0082, 9.0, 2.2479, -26.7}
URANUS_DATA :: planet_data{195, 0.0029, 4, 1.3936, -97.8}
NEPTUNE_DATA :: planet_data{209.0, 0.0015, 3.88, 0.6666, -28.3}
PLUTO_DATA :: planet_data{218, 0.00097, 0.19, 0.1569, -122.5}

