shader_type canvas_item;

// Port of "Page curl" by Eduardo Castineyra.

uniform sampler2D img : source_color;
uniform vec2 rect_size = vec2(400.0, 500.0);
uniform vec2 img_size = vec2(1.0, 1.0);
uniform float radius : hint_range(0.0, 80.0) = 20.0;       // rounded corner
uniform float curl_radius : hint_range(0.02, 0.3) = 0.1;
uniform float progress : hint_range(0.0, 1.0) = 1.0;
uniform float peel_tilt : hint_range(0.0, 2.0) = 0.3;

vec2 cover(vec2 uv) {
	float ra = rect_size.x / rect_size.y;
	float ia = img_size.x / img_size.y;
	if (ia > ra) {
		uv.x = (uv.x - 0.5) * (ra / ia) + 0.5;
	} else {
		uv.y = (uv.y - 0.5) * (ia / ra) + 0.5;
	}
	return uv;
}

float rounded_alpha(vec2 puv) {
	vec2 p = puv * rect_size;
	vec2 h = rect_size * 0.5;
	vec2 q = abs(p - h) - (h - vec2(radius));
	float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
	float aa = clamp(fwidth(d), 0.75, 2.0);
	return 1.0 - smoothstep(-aa, aa, d);
}

vec2 curlFun(float t, float maxt, float dist, float r) {
	vec2 ret = vec2(t, 1.0);
	if (t < dist - r) {
		return ret; // before the curl (flat)
	}
	if (t > dist + r) {
		return vec2(-1.0); // after the curl
	}
	// Inside the curl.
	float a = asin(clamp((t - dist) / r, -1.0, 1.0));
	float ca = -a + PI;
	ret.x = dist + ca * r;
	ret.y = cos(ca);
	if (ret.x < maxt) {
		return ret; // back face
	}
	if (t < dist) {
		return vec2(t, 1.0); // front face before the curve starts
	}
	ret.y = cos(a);
	ret.x = dist + a * r;
	return ret.x < maxt ? ret : vec2(-1.0); // front face curve
}

void fragment() {
	vec2 iRes = rect_size;
	vec2 fragCoord = UV * iRes;
	vec2 uv = fragCoord / iRes.x;
	vec2 ur = vec2(1.0, iRes.y / iRes.x);

	vec2 dir = normalize(vec2(1.0, peel_tilt));
	float maxd = dot(ur, dir); // farthest projection on the page, for a full sweep
	float max_mag = (maxd + 3.0 * curl_radius) / (1.0 + 4.0 * curl_radius);
	float mag = mix(0.03, max_mag, progress);
	vec2 mouse = dir * mag;
	float dc = length(mouse * (1.0 + 4.0 * curl_radius)) - 2.0 * curl_radius;
	vec3 cyl = vec3(normalize(mouse), dc);

	vec2 s = ur - uv;
	float d = dot(s, cyl.xy);
	vec2 end = abs((ur - s) / cyl.xy);
	float maxt = d + min(end.x, end.y);
	vec2 cf = curlFun(d, maxt, cyl.z, curl_radius);
	vec2 tuv = s + cyl.xy * (cf.x - d);

	float shadow = 1.0 - smoothstep(0.0, curl_radius * 2.0, -(d - cyl.z));
	shadow *= smoothstep(-curl_radius, curl_radius, (maxt - (cf.x + 1.5 * PI * curl_radius + curl_radius)));

	vec4 outcol = vec4(0.0); // "next page", transparent for us
	if (cf.x > 0.0) {
		vec3 tex = texture(img, cover((ur - tuv) / ur)).rgb; // un-mirror the lookup
		vec3 rgb = cf.y > 0.0
			? tex * cf.y * (1.0 - shadow)          // front face
			: (tex * 0.25 + 0.75) * (-cf.y);        // back face
		outcol = vec4(rgb, 1.0);
	}

	outcol.a *= rounded_alpha(UV);
	COLOR = outcol;
}
