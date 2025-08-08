#version 450

layout (location = 0) in vec3 InputColor;
layout (location = 0) out vec4 OutputColor;

void
main()
{
	OutputColor = vec4(InputColor, 1);
}

