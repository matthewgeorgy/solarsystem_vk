package main

import os 		"core:os"
import strings	"core:strings"
import strconv 	"core:strconv"
import libc		"core:c/libc"

mesh_vertex :: struct
{
	Vertex : v3,
	Normal : v3,
}

mesh :: struct
{
	Vertices : [dynamic]mesh_vertex,
}

LoadMesh :: proc(Filename : string) -> mesh
{
	Mesh : mesh

	Vertices : [dynamic]v3
	Normals : [dynamic]v3
	VertexIndices : [dynamic]i32
	NormalIndices : [dynamic]i32

	File, ok := os.read_entire_file(Filename)
	defer delete(File)

	if ok
	{
		StringFile := string(File)

		for Line in strings.split_lines_iterator(&StringFile)
		{
			Trimmed := strings.trim(Line, " ")
			Tokens := strings.fields(Trimmed)

			if len(Tokens) != 0
			{
				Header := Tokens[0]
				Components := Tokens[1:]

				if strings.compare(Header, "v") == 0 // vertex
				{
					V0 := cast(f32)libc.atof(strings.clone_to_cstring(Components[0]))
					V1 := cast(f32)libc.atof(strings.clone_to_cstring(Components[1]))
					V2 := cast(f32)libc.atof(strings.clone_to_cstring(Components[2]))

					append(&Vertices, v3{V0, V1,V2})
				}
				else if strings.compare(Header, "vn") == 0 // normal
				{
					N0 := cast(f32)libc.atof(strings.clone_to_cstring(Components[0]))
					N1 := cast(f32)libc.atof(strings.clone_to_cstring(Components[1]))
					N2 := cast(f32)libc.atof(strings.clone_to_cstring(Components[2]))

					append(&Normals, v3{N0, N1,N2})
				}
				else if strings.compare(Header, "f") == 0 // face
				{
					if len(Components) == 3
					{
						Point0 := strings.split(Components[0], "/")
						Point1 := strings.split(Components[1], "/")
						Point2 := strings.split(Components[2], "/")

						append(&VertexIndices, libc.atoi(strings.clone_to_cstring(Point0[0])))
						append(&VertexIndices, libc.atoi(strings.clone_to_cstring(Point1[0])))
						append(&VertexIndices, libc.atoi(strings.clone_to_cstring(Point2[0])))

						append(&NormalIndices, libc.atoi(strings.clone_to_cstring(Point0[2])))
						append(&NormalIndices, libc.atoi(strings.clone_to_cstring(Point1[2])))
						append(&NormalIndices, libc.atoi(strings.clone_to_cstring(Point2[2])))
					}
				}
			}
		}

		for I := 0; I < len(VertexIndices); I += 1
		{
			VertexIndex := VertexIndices[I] - 1
			NormalIndex := NormalIndices[I] - 1

			Vertex := Vertices[VertexIndex]
			Normal := Normalize(Normals[NormalIndex])

			append(&Mesh.Vertices, mesh_vertex{Vertex, Normal})
		}
	}

	return Mesh
}

