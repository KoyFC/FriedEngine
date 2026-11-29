#pragma once

// The physics3d module's jolt backend (see modules.json). Worlds and bodies are handles, as everything native is, in meters, radians and kilograms. A collider is a body here, and its handle is the body's. The same functions are in jolt_stub.cpp for the platforms that do not use the backend, where nothing is made and every call does nothing.
//
// A turn is a 3x3 matrix of nine numbers, row by row, the way Rotation.toMatrix writes it. A shape is seven numbers: its kind (0 box, 1 sphere, 2 capsule, 3 cylinder), the size of its box along x, y and z, and the center of the box from the body's origin. A material is six: density, friction, restitution, isSensor (0 or 1), and the layers the body is on and the layers it meets, of which Jolt keeps 16 bits each.
extern "C"
{
    int fried_jph_world_create(double gravityX, double gravityY, double gravityZ);
    // Destroys the world with its bodies, whose handles stop being valid.
    void fried_jph_world_destroy(int world);
    void fried_jph_world_step(int world, double seconds, int collisionSteps);

    // type: 0 static, 1 kinematic, 2 dynamic. A kinematic body here is a dynamic one that gravity does not pull and that does not turn, since Jolt's own kinematic body would go through static ones.
    int fried_jph_body_create(int world, int type, double x, double y, double z, const double *turn, const double *shape, const double *material);
    void fried_jph_body_destroy(int body);
    void fried_jph_body_set_shape(int body, const double *shape, const double *material);
    void fried_jph_body_set_transform(int body, double x, double y, double z, const double *turn);
    // Writes x, y and z, then the nine numbers of the turn.
    void fried_jph_body_get_transform(int body, double *out);
    void fried_jph_body_set_velocity(int body, double x, double y, double z, double angularX, double angularY, double angularZ);
    // Writes the velocity along x, y and z and the angular one about each.
    void fried_jph_body_get_velocity(int body, double *out);
    void fried_jph_body_set_options(int body, double gravityScale, int fixedRotation, int bullet, int enabled);

    // Casts a ray from the origin along the translation, whose length is how far it goes, against the bodies on the layers of mask. Returns the nearest body it hits, or -1, and writes the point, the normal and the fraction of the translation to out.
    int fried_jph_raycast(int world, double originX, double originY, double originZ, double translationX, double translationY, double translationZ, unsigned int mask, double *out);
    // Writes the handle of every body on the layers of mask whose box overlaps the one given, up to max, and returns how many.
    int fried_jph_overlap_box(int world, double minX, double minY, double minZ, double maxX, double maxY, double maxZ, unsigned int mask, int *out, int max);
    // The contacts that began and ended in the last step, and the bodies that entered and left a sensor, as three ints each: the two bodies and 1 for begun or 0 for ended. Returns how many it wrote, at most max.
    int fried_jph_contact_events(int world, int *out, int max);
}
