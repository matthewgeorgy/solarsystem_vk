@echo off

if not exist build\ (
	mkdir build
)

pushd build\

if not exist imgui\ (
	mkdir imgui
)

pushd imgui\

set IMGUI_BINDING_COMPILE_FLAGS=/I ../../source/imgui /I %VULKAN_SDK%\Include /nologo /c /FC /W4 /MP /Zi /D IMGUI_IMPL_VULKAN_NO_PROTOTYPES
set IMGUI_BINDING_SOURCE=../../source/imgui/*.cpp

cl %IMGUI_BINDING_COMPILE_FLAGS% %IMGUI_BINDING_SOURCE%

lib *.obj /OUT:../../source/imgui_bindings.lib /LIBPATH:%VULKAN_SDK%\Lib

popd
popd

odin build source\ -out:build\main.exe -debug

dxc -Zi -fvk-use-dx-layout -spirv -T vs_6_0 -E main source\shaders\shader.vs -Fo build\shader_vs.cso
dxc -Zi -fvk-use-dx-layout -spirv -T ps_6_0 -E main source\shaders\shader.ps -Fo build\shader_ps.cso

