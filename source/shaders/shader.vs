struct ps_input
{
	float4 Pos : SV_Position;
	float2 TexCoord : TEXCOORD;
};

struct vertex
{
	float3 Pos;
	float2 TexCoord;
	float3 Normal;
};

struct transform
{
	float4x4 World, View, Proj;
};

struct push_constants
{
	uint VertexBufferID;
	uint TransformBufferID;
	uint TextureID;
	uint SamplerID;
};

[[vk::push_constant]] push_constants PushConstants;
StructuredBuffer<vertex> VertexBuffers[] : register(t0, space0);
StructuredBuffer<transform> TransformBuffers[] : register(t0, space0);

ps_input
main(uint VertexID : SV_VertexID)
{
	ps_input Output;

	vertex Input = VertexBuffers[PushConstants.VertexBufferID][VertexID];
	transform Transform = TransformBuffers[PushConstants.TransformBufferID][0];

	Output.Pos = mul(Transform.World, float4(Input.Pos, 1));
	Output.Pos = mul(Transform.View, Output.Pos);
	Output.Pos = mul(Transform.Proj, Output.Pos);

	Output.TexCoord = Input.TexCoord;

	return Output;
}

