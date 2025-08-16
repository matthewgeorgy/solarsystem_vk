struct ps_input
{
	float4 Pos : SV_Position;
	float3 TexCoord : TEXCOORD;
};

struct vertex
{
	float3 Pos;
};

struct transform
{
	float4x4 World, View, Proj;
};

struct push_constants
{
	float4x4 ViewProj;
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

	Output.Pos = mul(PushConstants.ViewProj, float4(Input.Pos, 1));

	Output.TexCoord = Input.Pos;

	return Output;
}

