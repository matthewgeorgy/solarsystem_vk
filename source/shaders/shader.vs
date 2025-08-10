struct vs_input
{
	float2 Pos : POSITION0;
	float3 Color : COLOR0;
};

struct ps_input
{
	float4 Pos : SV_Position;
	float3 Color : COLOR;
};

struct transform
{
	float4x4 World, View, Proj;
};

struct push_constants
{
	uint FrameIndex;
};

[[vk::push_constant]] push_constants PushConstants;
StructuredBuffer<transform> TransformBuffers[] : register(t0, space0);

ps_input
main(vs_input Input)
{
	ps_input Output;

	transform Transform = TransformBuffers[PushConstants.FrameIndex][0];

	Output.Pos = mul(Transform.World, float4(Input.Pos, 0.5, 1));
	Output.Pos = mul(Transform.View, Output.Pos);
	Output.Pos = mul(Transform.Proj, Output.Pos);

	Output.Color = Input.Color;

	return Output;
}

