#version 450
#extension GL_EXT_nonuniform_qualifier : require

layout (location = 0) in vec2 Position;
layout (location = 1) in vec3 Color;

layout (location = 0) out vec3 OutColor;

layout(push_constant) uniform PushConstant
{
	int FrameIndex;
};

layout (set = 0, binding = 0) buffer transform
{
	mat4 World, View, Proj;
} Transforms[];

void
main()
{
	mat4 World = Transforms[FrameIndex].World;
	mat4 View = Transforms[FrameIndex].View;
	mat4 Proj = Transforms[FrameIndex].Proj;

	gl_Position = Proj * View * World * vec4(Position, 0.5, 1);

	OutColor = Color;
}

