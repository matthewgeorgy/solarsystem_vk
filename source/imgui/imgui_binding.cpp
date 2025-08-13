#include "imgui_binding.h"
#include "imgui.h"

#define VOLK_IMPLEMENTATION
#include "volk.h"

#include <stdio.h>
#include <stdlib.h>

IMGUI_BINDING_API
void
Init(init_data *InitData)
{
	VkResult Res = volkInitialize();
	volkLoadInstance(InitData->Instance);
	volkLoadDevice(InitData->Device);

	ImGui::CreateContext();

	ImGui_ImplGlfw_InitForVulkan(InitData->Window, true);

	ImGui_ImplVulkan_InitInfo InitInfo = {};

	VkPhysicalDeviceProperties Props;
	vkGetPhysicalDeviceProperties(InitData->PhysicalDevice, &Props);

	InitInfo.ApiVersion = VK_API_VERSION_1_3;
	InitInfo.Instance = InitData->Instance;
	InitInfo.PhysicalDevice = InitData->PhysicalDevice;
	InitInfo.Device = InitData->Device;
	InitInfo.Queue = InitData->Queue;
	InitInfo.QueueFamily = InitData->QueueFamily;
	InitInfo.MinImageCount = InitData->MinImageCount;
	InitInfo.ImageCount = InitData->ImageCount;
	InitInfo.DescriptorPoolSize = IMGUI_IMPL_VULKAN_MINIMUM_IMAGE_SAMPLER_POOL_SIZE;
	InitInfo.UseDynamicRendering = true;
    InitInfo.PipelineRenderingCreateInfo.sType = VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO;
    InitInfo.PipelineRenderingCreateInfo.colorAttachmentCount = 1;
    InitInfo.PipelineRenderingCreateInfo.pColorAttachmentFormats = &InitData->ColorFormat;
    InitInfo.PipelineRenderingCreateInfo.depthAttachmentFormat = InitData->DepthFormat;

	ImGui_ImplVulkan_LoadFunctions(VK_API_VERSION_1_3, [](const char *function_name, void *vulkan_instance) {
    	return vkGetInstanceProcAddr(*(reinterpret_cast<VkInstance *>(vulkan_instance)), function_name);
  	}, &InitData->Instance);

	ImGui_ImplVulkan_Init(&InitInfo);
}

IMGUI_BINDING_API
void
NewFrame()
{
	ImGui_ImplVulkan_NewFrame();
	ImGui_ImplGlfw_NewFrame();
	ImGui::NewFrame();
}

IMGUI_BINDING_API
void
Render(VkCommandBuffer CommandBuffer)
{
	ImGui::Render();
	ImGui_ImplVulkan_RenderDrawData(ImGui::GetDrawData(), CommandBuffer);
}

IMGUI_BINDING_API
void
ShowDemoWindow()
{
	ImGui::ShowDemoWindow();
}

IMGUI_BINDING_API
void
Begin(char *Text)
{
	ImGui::Begin(Text);
}

IMGUI_BINDING_API
void
End()
{
	ImGui::End();
}

IMGUI_BINDING_API
void
Checkbox(char *Text,
		 bool *Data)
{
	ImGui::Checkbox(Text, Data);
}

IMGUI_BINDING_API
void
Text(char *Text)
{
	ImGui::Text(Text);
}

IMGUI_BINDING_API
void
DragFloat(char *Label,
		  float *Value,
		  float Speed,
		  float Min,
		  float Max)
{
	ImGui::DragFloat(Label, Value, Speed, Min, Max);
}

IMGUI_BINDING_API
bool
Button(char *Text)
{
	return ImGui::Button(Text);
}

