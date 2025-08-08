@echo off

if not exist build\ (
	mkdir build
)

odin build source\ -out:build\main.exe -debug

glslc -fshader-stage=vert source\shaders\vert.glsl -o build\vert.spv
glslc -fshader-stage=frag source\shaders\frag.glsl -o build\frag.spv

