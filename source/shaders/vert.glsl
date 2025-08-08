#version 450

vec2 Positions[3] = vec2[]
(
	vec2( 0.0f, -0.5f),
	vec2( 0.5f,  0.5f),
	vec2(-0.5f,  0.5f)
);

void
main()
{
	gl_Position = vec4(Positions[gl_VertexIndex], 0, 1);
}

