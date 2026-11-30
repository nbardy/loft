{{CAMERA_STATE}}
@group(1) @binding(2) var<storage,read_write> ExposureCamera:array<FilmCamera>;
@compute @workgroup_size(1) fn remember(){ExposureCamera[0]=film_camera();}
