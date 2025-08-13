#ifndef __IMGUI_BINDING_H__
#define __IMGUI_BINDING_H__

#include "imgui.h"
#include "imgui_impl_glfw.h"
#include "imgui_impl_vulkan.h"
#include "vulkan/vulkan_core.h"

#define IMGUI_BINDING_API	extern "C"

struct init_data
{
	GLFWwindow 			*Window;
	VkInstance 			Instance;
	VkPhysicalDevice	PhysicalDevice;
	VkDevice 			Device;
	VkQueue 			Queue;
    uint32_t			QueueFamily;
    uint32_t 			MinImageCount;
    uint32_t 			ImageCount;
 	VkFormat 			ColorFormat;
	VkFormat 			DepthFormat;
};

IMGUI_BINDING_API		void Init(init_data *InitData);
IMGUI_BINDING_API		void NewFrame();
IMGUI_BINDING_API		void Render(VkCommandBuffer CommandBuffer);
IMGUI_BINDING_API		void ShowDemoWindow();

IMGUI_BINDING_API		void Begin(char *Text);
IMGUI_BINDING_API		void End();
IMGUI_BINDING_API		void Checkbox(char *Text, bool *Data);
IMGUI_BINDING_API		void Text(char *Text);
IMGUI_BINDING_API		void DragFloat(char *Label, float *Value, float Speed, float Min, float Max);
IMGUI_BINDING_API		bool Button(char *Text);

#endif // __IMGUI_BINDING_H__
