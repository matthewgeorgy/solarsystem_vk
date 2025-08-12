@echo off

if not exist build\ (
	mkdir build
)

odin build source\ -out:build\main.exe -debug

dxc -Zi -fvk-use-dx-layout -spirv -T vs_6_0 -E main source\shaders\shader.vs -Fo build\shader_vs.cso
dxc -Zi -fvk-use-dx-layout -spirv -T ps_6_0 -E main source\shaders\shader.ps -Fo build\shader_ps.cso

pushd build\

if not exist imgui\ (
	mkdir imgui
)

pushd imgui\

set VULKAN_INCLUDE_DIR=%VULKAN_SDK%\Include
set IMGUI_BINDING_COMPILE_FLAGS=/I ../../source/imgui /I %VULKAN_INCLUDE_DIR% /nologo /c /FC /W4 /Zi /MP
set IMGUI_BINDING_SOURCE=../../source/imgui/*.cpp

cl %IMGUI_BINDING_COMPILE_FLAGS% %IMGUI_BINDING_SOURCE%

popd

lib imgui/*.obj /OUT:imgui_bindings.lib

popd

