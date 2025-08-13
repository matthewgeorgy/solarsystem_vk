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

#endif // __IMGUI_BINDING_H__
