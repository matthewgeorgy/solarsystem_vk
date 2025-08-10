@echo off

if not exist build\ (
	mkdir build
)

odin build source\ -out:build\main.exe -debug

REM glslc -fshader-stage=vert source\shaders\vert.glsl -o build\vert.spv
REM glslc -fshader-stage=frag source\shaders\frag.glsl -o build\frag.spv

dxc -Zi -fvk-use-dx-layout -spirv -T vs_6_0 -E main source\shaders\shader.vs -Fo build\shader_vs.cso
dxc -Zi -fvk-use-dx-layout -spirv -T ps_6_0 -E main source\shaders\shader.ps -Fo build\shader_ps.cso

