package main

import math		"core:math"
import linalg 	"core:math/linalg"

v2f	:: [2]f32
v2i :: [2]i32
v2u :: [2]u32
v2 	:: v2f

v3f	:: [3]f32
v3i :: [3]i32
v3u :: [3]u32
v3 	:: v3f

v4f	:: [4]f32
v4i :: [4]i32
v4u :: [4]u32
v4 	:: v4f

m4f :: matrix[4, 4]f32
m4	:: m4f

Cross 			:: linalg.cross
Dot 			:: linalg.dot
Normalize 		:: linalg.normalize
Length 			:: linalg.length
LengthSquared	:: linalg.length2
SquareRoot 		:: math.sqrt_f32
Abs 			:: abs
Min 			:: min
Max 			:: max
Sin				:: math.sin_f32
Cos				:: math.cos_f32
ACos			:: math.acos_f32
ATan2			:: math.atan2_f32
Tan				:: math.tan_f32
Pow				:: math.pow_f32
DegsToRads		:: math.to_radians_f32
RadsToDegs		:: math.to_degrees_f32
Clamp			:: clamp

F32_MAX 		:: 3.402823466e+38
PI				: f32 : math.PI
INV_PI			: f32 : 1.0 / PI
MAT4_IDENTITY 	:: linalg.MATRIX4F32_IDENTITY

Mat4Translate :: proc(Vec : v3) -> m4
{
	Mat := MAT4_IDENTITY

	Mat[0, 3] = Vec.x
	Mat[1, 3] = Vec.y
	Mat[2, 3] = Vec.z

	return Mat
}

Mat4Scale :: proc(Scale : f32) -> m4
{
	Mat := MAT4_IDENTITY

	Mat[0, 0] = Scale
	Mat[1, 1] = Scale
	Mat[2, 2] = Scale

	return Mat
}

Mat4Rotate :: proc(Angle : f32, Axis : v3) -> m4
{
	Mat : m4

	C := Cos(DegsToRads(Angle))
	C1 := 1 - C
	S := Sin(DegsToRads(Angle))
	Vec := Normalize(Axis)

	Mat[0, 0] = (C1 * Vec.x * Vec.x) + C;
    Mat[1, 0] = (C1 * Vec.x * Vec.y) + S * Vec.z;
    Mat[2, 0] = (C1 * Vec.x * Vec.z) - S * Vec.y;

    Mat[0, 1] = (C1 * Vec.x * Vec.y) - S * Vec.z;
    Mat[1, 1] = (C1 * Vec.y * Vec.y) + C;
    Mat[2, 1] = (C1 * Vec.y * Vec.z) + S * Vec.x;

    Mat[0, 2] = (C1 * Vec.x * Vec.z) + S * Vec.y;
    Mat[1, 2] = (C1 * Vec.y * Vec.z) - S * Vec.x;
    Mat[2, 2] = (C1 * Vec.z * Vec.z) + C;

    Mat[3, 3] = 1.0

	return Mat
}

Mat4PerspectiveRH :: proc(FOV, AspectRatio, NearPlane, FarPlane : f32) -> m4
{
	Mat := MAT4_IDENTITY

	t := Tan(DegsToRads(FOV) * 0.5)
	Delta := FarPlane - NearPlane

	Mat[0, 0] = 1 / (AspectRatio * t)
	Mat[1, 1] = 1 / t
	Mat[2, 2] = -1 * (FarPlane + NearPlane) / Delta
	Mat[3, 2] = -1
	Mat[2, 3] = -2.0 * FarPlane * NearPlane / Delta

	return Mat
}

Mat4LookAtRH :: proc(Eye, Center, Up : v3) -> m4
{
	Mat : m4

	f := Normalize(Center - Eye)
	s := Normalize(Cross(f, Up))
	u := Cross(s, f)

	Mat[0, 0] =  s.x
	Mat[1, 0] =  u.x
	Mat[2, 0] = -f.x

	Mat[0, 1] =  s.y
	Mat[1, 1] =  u.y
	Mat[2, 1] = -f.y

	Mat[0, 2] =  s.z
	Mat[1, 2] =  u.z
	Mat[2, 2] = -f.z

	Mat[0, 3] = -Dot(s, Eye)
	Mat[1, 3] = -Dot(u, Eye)
	Mat[2, 3] =  Dot(f, Eye)

	Mat[3, 3] = 1.0

	return Mat
}


