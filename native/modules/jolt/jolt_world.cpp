#include "modules/jolt/jolt_world.h"

#include "handle_pool.h"
#include "last_error.h"

#include <Jolt/Jolt.h>

#include <Jolt/Core/Factory.h>
#include <Jolt/Core/JobSystemSingleThreaded.h>
#include <Jolt/Core/TempAllocator.h>
#include <Jolt/Physics/Body/BodyCreationSettings.h>
#include <Jolt/Physics/Body/BodyFilter.h>
#include <Jolt/Physics/Body/BodyLock.h>
#include <Jolt/Physics/Collision/BroadPhase/BroadPhaseLayerInterfaceMask.h>
#include <Jolt/Physics/Collision/BroadPhase/ObjectVsBroadPhaseLayerFilterMask.h>
#include <Jolt/Physics/Collision/CastResult.h>
#include <Jolt/Physics/Collision/ContactListener.h>
#include <Jolt/Physics/Collision/ObjectLayerPairFilterMask.h>
#include <Jolt/Physics/Collision/RayCast.h>
#include <Jolt/Physics/Collision/Shape/BoxShape.h>
#include <Jolt/Physics/Collision/Shape/CapsuleShape.h>
#include <Jolt/Physics/Collision/Shape/CylinderShape.h>
#include <Jolt/Physics/Collision/Shape/RotatedTranslatedShape.h>
#include <Jolt/Physics/Collision/Shape/SphereShape.h>
#include <Jolt/Physics/PhysicsSystem.h>
#include <Jolt/RegisterTypes.h>

#include <algorithm>
#include <cstdint>
#include <unordered_map>
#include <vector>

#if defined(__vita__) || defined(__3DS__) || defined(__SWITCH__)
#include <malloc.h>

// Jolt's aligned allocation calls it, and the C libraries of the Vita, the 3DS and the Switch only have memalign.
extern "C" int posix_memalign(void **memory, size_t alignment, size_t size)
{
    *memory = memalign(alignment, size);
    return *memory ? 0 : 12;
}
#endif

namespace
{
    constexpr double c_defaultConvexRadius = 0.05;
    constexpr double c_minimumSize = 0.001;
    constexpr uint32_t c_layerBits = 0xFFFF;
    constexpr int c_motionStatic = 0;
    constexpr int c_motionKinematic = 1;
    constexpr int c_motionDynamic = 2;

    bool s_isReady = false;

    void ensureJolt()
    {
        if (!s_isReady)
        {
            s_isReady = true;
            JPH::RegisterDefaultAllocator();
            JPH::Factory::sInstance = new JPH::Factory();
            JPH::RegisterTypes();
        }
    }

    // Tells the world's events apart by the handles of the bodies, which the listener finds from the body's id.
    class Listener : public JPH::ContactListener
    {
    public:
        std::vector<int> m_events;
        const std::unordered_map<uint32_t, int> *m_handles = nullptr;

        void OnContactAdded(const JPH::Body &first, const JPH::Body &second, const JPH::ContactManifold &, JPH::ContactSettings &) override
        {
            add(first.GetID(), second.GetID(), 1);
        }

        void OnContactRemoved(const JPH::SubShapeIDPair &pair) override
        {
            add(pair.GetBody1ID(), pair.GetBody2ID(), 0);
        }

    private:
        int handleOf(const JPH::BodyID &id) const
        {
            auto found = m_handles->find(id.GetIndexAndSequenceNumber());
            return found == m_handles->end() ? -1 : found->second;
        }

        void add(const JPH::BodyID &first, const JPH::BodyID &second, int isBegin)
        {
            int a = handleOf(first);
            int b = handleOf(second);
            if (a >= 0 && b >= 0)
            {
                m_events.push_back(a);
                m_events.push_back(b);
                m_events.push_back(isBegin);
            }
        }
    };

    struct World
    {
        JPH::BroadPhaseLayerInterfaceMask m_layers{1};
        JPH::ObjectVsBroadPhaseLayerFilterMask m_layersVsObjects{m_layers};
        JPH::ObjectLayerPairFilterMask m_pairs;
        JPH::PhysicsSystem m_system;
        JPH::TempAllocatorImplWithMallocFallback m_temp{4 * 1024 * 1024};
        JPH::JobSystemSingleThreaded m_jobs{JPH::cMaxPhysicsJobs};
        Listener m_listener;
        std::unordered_map<uint32_t, int> m_handles;
        bool m_isOptimized = false;
    };

    struct Body
    {
        JPH::BodyID m_id;
        int m_world;
        int m_type;
        bool m_isAdded;
        bool m_isTranslationOnly;
    };

    HandlePool<World> s_worlds;
    HandlePool<Body> s_bodies;

    JPH::Vec3 vec(double x, double y, double z)
    {
        return JPH::Vec3((float)x, (float)y, (float)z);
    }

    JPH::Quat quaternionOf(const double *turn)
    {
        JPH::Mat44 matrix(JPH::Vec4((float)turn[0], (float)turn[3], (float)turn[6], 0.0f), JPH::Vec4((float)turn[1], (float)turn[4], (float)turn[7], 0.0f),
                          JPH::Vec4((float)turn[2], (float)turn[5], (float)turn[8], 0.0f), JPH::Vec4(0.0f, 0.0f, 0.0f, 1.0f));
        return matrix.GetQuaternion().Normalized();
    }

    void writeTurn(JPH::QuatArg rotation, double *out)
    {
        JPH::Mat44 matrix = JPH::Mat44::sRotation(rotation);
        for (int row = 0; row < 3; ++row)
        {
            for (int column = 0; column < 3; ++column)
            {
                out[row * 3 + column] = matrix(row, column);
            }
        }
    }

    JPH::ObjectLayer layerOf(const double *material)
    {
        return JPH::ObjectLayerPairFilterMask::sGetObjectLayer((uint32_t)(unsigned int)material[4] & c_layerBits, (uint32_t)(unsigned int)material[5] & c_layerBits);
    }

    // The shape of seven numbers: a box, sphere, capsule or cylinder fitted in the box, moved to its center.
    JPH::RefConst<JPH::Shape> makeShape(const double *shape, const double *material)
    {
        float sizeX = (float)std::max(c_minimumSize, shape[1]);
        float sizeY = (float)std::max(c_minimumSize, shape[2]);
        float sizeZ = (float)std::max(c_minimumSize, shape[3]);
        float sideRadius = std::min(sizeX, sizeZ) * 0.5f;
        JPH::Ref<JPH::ConvexShapeSettings> inner;
        switch ((int)shape[0])
        {
        case 1:
            inner = new JPH::SphereShapeSettings(std::min(sideRadius, sizeY * 0.5f));
            break;
        case 2:
            inner = new JPH::CapsuleShapeSettings(std::max(0.0f, sizeY * 0.5f - sideRadius), sideRadius);
            break;
        case 3:
            inner = new JPH::CylinderShapeSettings(sizeY * 0.5f, sideRadius, std::min((float)c_defaultConvexRadius, std::min(sideRadius, sizeY * 0.5f)));
            break;
        default:
            inner = new JPH::BoxShapeSettings(JPH::Vec3(sizeX * 0.5f, sizeY * 0.5f, sizeZ * 0.5f),
                                              std::min((float)c_defaultConvexRadius, std::min(std::min(sizeX, sizeY), sizeZ) * 0.5f));
            break;
        }
        inner->SetDensity((float)std::max(0.0001, material[0]));

        JPH::ShapeSettings::ShapeResult result;
        if (shape[4] != 0 || shape[5] != 0 || shape[6] != 0)
        {
            JPH::RotatedTranslatedShapeSettings moved(vec(shape[4], shape[5], shape[6]), JPH::Quat::sIdentity(), inner);
            result = moved.Create();
        }
        else
        {
            result = inner->Create();
        }
        if (result.HasError())
        {
            fried_set_last_error(result.GetError().c_str());
            return nullptr;
        }
        return result.Get();
    }

    struct LayerFilter : public JPH::ObjectLayerFilter
    {
        uint32_t m_mask;

        explicit LayerFilter(unsigned int mask) : m_mask(mask & c_layerBits) {}

        bool ShouldCollide(JPH::ObjectLayer layer) const override
        {
            return (JPH::ObjectLayerPairFilterMask::sGetGroup(layer) & m_mask) != 0;
        }
    };

    // Sensors are triggers, which a ray passes through.
    struct SolidFilter : public JPH::BodyFilter
    {
        bool ShouldCollideLocked(const JPH::Body &body) const override
        {
            return !body.IsSensor();
        }
    };

    struct OverlapCollector : public JPH::CollideShapeBodyCollector
    {
        const std::unordered_map<uint32_t, int> *m_handles;
        int *m_out;
        int m_max;
        int m_count = 0;

        OverlapCollector(const std::unordered_map<uint32_t, int> *handles, int *out, int max) : m_handles(handles), m_out(out), m_max(max) {}

        void AddHit(const JPH::BodyID &id) override
        {
            auto found = m_handles->find(id.GetIndexAndSequenceNumber());
            if (found != m_handles->end() && m_count < m_max)
            {
                m_out[m_count++] = found->second;
            }
            if (m_count >= m_max)
            {
                ForceEarlyOut();
            }
        }
    };
}

int fried_jph_world_create(double gravityX, double gravityY, double gravityZ)
{
    ensureJolt();
    World *world = new World();
    world->m_system.Init(4096, 0, 16384, 4096, world->m_layers, world->m_layersVsObjects, world->m_pairs);
    world->m_system.SetGravity(vec(gravityX, gravityY, gravityZ));
    world->m_listener.m_handles = &world->m_handles;
    world->m_system.SetContactListener(&world->m_listener);
    return s_worlds.store(world);
}

void fried_jph_world_destroy(int world)
{
    World *found = s_worlds.get(world);
    if (!found)
    {
        return;
    }
    for (int handle = 0; handle < s_bodies.capacity(); ++handle)
    {
        Body *body = s_bodies.get(handle);
        if (body && body->m_world == world)
        {
            delete s_bodies.release(handle);
        }
    }
    delete s_worlds.release(world);
}

void fried_jph_world_step(int world, double seconds, int collisionSteps)
{
    World *found = s_worlds.get(world);
    if (!found)
    {
        return;
    }
    if (!found->m_isOptimized)
    {
        found->m_isOptimized = true;
        found->m_system.OptimizeBroadPhase();
    }
    found->m_listener.m_events.clear();
    found->m_system.Update((float)seconds, collisionSteps, &found->m_temp, &found->m_jobs);
}

int fried_jph_body_create(int world, int type, double x, double y, double z, const double *turn, const double *shape, const double *material)
{
    World *owner = s_worlds.get(world);
    if (!owner)
    {
        fried_set_last_error("The physics world does not exist");
        return -1;
    }
    JPH::RefConst<JPH::Shape> made = makeShape(shape, material);
    if (!made)
    {
        return -1;
    }
    bool isSensor = material[3] != 0;
    // A static sensor is made a kinematic one, which detects sleeping bodies too.
    JPH::EMotionType motion = type == c_motionStatic ? (isSensor ? JPH::EMotionType::Kinematic : JPH::EMotionType::Static) : JPH::EMotionType::Dynamic;
    JPH::BodyCreationSettings settings(made, JPH::RVec3((float)x, (float)y, (float)z), quaternionOf(turn), motion, layerOf(material));
    settings.mFriction = (float)material[1];
    settings.mRestitution = (float)material[2];
    settings.mIsSensor = isSensor;
    bool isTranslationOnly = type == c_motionKinematic;
    if (isTranslationOnly)
    {
        settings.mAllowedDOFs = JPH::EAllowedDOFs::TranslationX | JPH::EAllowedDOFs::TranslationY | JPH::EAllowedDOFs::TranslationZ;
        settings.mGravityFactor = 0.0f;
    }
    JPH::BodyInterface &bodies = owner->m_system.GetBodyInterface();
    JPH::Body *created = bodies.CreateBody(settings);
    if (!created)
    {
        fried_set_last_error("The body could not be made");
        return -1;
    }
    bodies.AddBody(created->GetID(), motion == JPH::EMotionType::Static ? JPH::EActivation::DontActivate : JPH::EActivation::Activate);
    int handle = s_bodies.store(new Body{created->GetID(), world, type, true, isTranslationOnly});
    owner->m_handles[created->GetID().GetIndexAndSequenceNumber()] = handle;
    return handle;
}

void fried_jph_body_destroy(int body)
{
    Body *found = s_bodies.get(body);
    if (!found)
    {
        return;
    }
    World *owner = s_worlds.get(found->m_world);
    if (owner)
    {
        JPH::BodyInterface &bodies = owner->m_system.GetBodyInterface();
        if (found->m_isAdded)
        {
            bodies.RemoveBody(found->m_id);
        }
        bodies.DestroyBody(found->m_id);
        owner->m_handles.erase(found->m_id.GetIndexAndSequenceNumber());
    }
    delete s_bodies.release(body);
}

void fried_jph_body_set_shape(int body, const double *shape, const double *material)
{
    Body *found = s_bodies.get(body);
    World *owner = found ? s_worlds.get(found->m_world) : nullptr;
    if (!owner)
    {
        return;
    }
    JPH::RefConst<JPH::Shape> made = makeShape(shape, material);
    if (!made)
    {
        return;
    }
    JPH::BodyInterface &bodies = owner->m_system.GetBodyInterface();
    bodies.SetShape(found->m_id, made, true, JPH::EActivation::Activate);
    bodies.SetFriction(found->m_id, (float)material[1]);
    bodies.SetRestitution(found->m_id, (float)material[2]);
    bodies.SetObjectLayer(found->m_id, layerOf(material));
}

void fried_jph_body_set_transform(int body, double x, double y, double z, const double *turn)
{
    Body *found = s_bodies.get(body);
    World *owner = found ? s_worlds.get(found->m_world) : nullptr;
    if (owner)
    {
        owner->m_system.GetBodyInterface().SetPositionAndRotation(found->m_id, JPH::RVec3((float)x, (float)y, (float)z), quaternionOf(turn),
                                                                  found->m_type == c_motionStatic ? JPH::EActivation::DontActivate : JPH::EActivation::Activate);
    }
}

void fried_jph_body_get_transform(int body, double *out)
{
    for (int index = 0; index < 12; ++index)
    {
        out[index] = 0;
    }
    Body *found = s_bodies.get(body);
    World *owner = found ? s_worlds.get(found->m_world) : nullptr;
    if (owner)
    {
        JPH::RVec3 position;
        JPH::Quat rotation;
        owner->m_system.GetBodyInterface().GetPositionAndRotation(found->m_id, position, rotation);
        out[0] = position.GetX();
        out[1] = position.GetY();
        out[2] = position.GetZ();
        writeTurn(rotation, out + 3);
    }
}

void fried_jph_body_set_velocity(int body, double x, double y, double z, double angularX, double angularY, double angularZ)
{
    Body *found = s_bodies.get(body);
    World *owner = found ? s_worlds.get(found->m_world) : nullptr;
    if (owner && found->m_type != c_motionStatic)
    {
        owner->m_system.GetBodyInterface().SetLinearAndAngularVelocity(found->m_id, vec(x, y, z), vec(angularX, angularY, angularZ));
    }
}

void fried_jph_body_get_velocity(int body, double *out)
{
    for (int index = 0; index < 6; ++index)
    {
        out[index] = 0;
    }
    Body *found = s_bodies.get(body);
    World *owner = found ? s_worlds.get(found->m_world) : nullptr;
    if (owner)
    {
        JPH::Vec3 linear;
        JPH::Vec3 angular;
        owner->m_system.GetBodyInterface().GetLinearAndAngularVelocity(found->m_id, linear, angular);
        out[0] = linear.GetX();
        out[1] = linear.GetY();
        out[2] = linear.GetZ();
        out[3] = angular.GetX();
        out[4] = angular.GetY();
        out[5] = angular.GetZ();
    }
}

void fried_jph_body_set_options(int body, double gravityScale, int fixedRotation, int bullet, int enabled)
{
    Body *found = s_bodies.get(body);
    World *owner = found ? s_worlds.get(found->m_world) : nullptr;
    if (!owner)
    {
        return;
    }
    JPH::BodyInterface &bodies = owner->m_system.GetBodyInterface();
    if (found->m_type != c_motionStatic)
    {
        bodies.SetGravityFactor(found->m_id, (float)gravityScale);
        bodies.SetMotionQuality(found->m_id, bullet != 0 ? JPH::EMotionQuality::LinearCast : JPH::EMotionQuality::Discrete);
        bool isTranslationOnly = fixedRotation != 0;
        if (isTranslationOnly != found->m_isTranslationOnly)
        {
            JPH::BodyLockWrite lock(owner->m_system.GetBodyLockInterface(), found->m_id);
            if (lock.Succeeded())
            {
                JPH::Body &locked = lock.GetBody();
                JPH::EAllowedDOFs freedom = isTranslationOnly ? JPH::EAllowedDOFs::TranslationX | JPH::EAllowedDOFs::TranslationY | JPH::EAllowedDOFs::TranslationZ
                                                              : JPH::EAllowedDOFs::All;
                locked.GetMotionProperties()->SetMassProperties(freedom, locked.GetShape()->GetMassProperties());
                found->m_isTranslationOnly = isTranslationOnly;
            }
        }
    }
    if (enabled != 0 && !found->m_isAdded)
    {
        bodies.AddBody(found->m_id, JPH::EActivation::Activate);
        found->m_isAdded = true;
    }
    else if (enabled == 0 && found->m_isAdded)
    {
        bodies.RemoveBody(found->m_id);
        found->m_isAdded = false;
    }
}

int fried_jph_raycast(int world, double originX, double originY, double originZ, double translationX, double translationY, double translationZ,
                      unsigned int mask, double *out)
{
    World *found = s_worlds.get(world);
    if (!found)
    {
        return -1;
    }
    JPH::RRayCast ray(JPH::RVec3((float)originX, (float)originY, (float)originZ), vec(translationX, translationY, translationZ));
    JPH::RayCastResult hit;
    if (!found->m_system.GetNarrowPhaseQuery().CastRay(ray, hit, JPH::BroadPhaseLayerFilter(), LayerFilter(mask), SolidFilter()))
    {
        return -1;
    }
    auto handle = found->m_handles.find(hit.mBodyID.GetIndexAndSequenceNumber());
    if (handle == found->m_handles.end())
    {
        return -1;
    }
    JPH::RVec3 point = ray.GetPointOnRay(hit.mFraction);
    JPH::Vec3 normal = JPH::Vec3::sAxisY();
    JPH::BodyLockRead lock(found->m_system.GetBodyLockInterface(), hit.mBodyID);
    if (lock.Succeeded())
    {
        normal = lock.GetBody().GetWorldSpaceSurfaceNormal(hit.mSubShapeID2, point);
    }
    out[0] = point.GetX();
    out[1] = point.GetY();
    out[2] = point.GetZ();
    out[3] = normal.GetX();
    out[4] = normal.GetY();
    out[5] = normal.GetZ();
    out[6] = hit.mFraction;
    return handle->second;
}

int fried_jph_overlap_box(int world, double minX, double minY, double minZ, double maxX, double maxY, double maxZ, unsigned int mask, int *out, int max)
{
    World *found = s_worlds.get(world);
    if (!found)
    {
        return 0;
    }
    OverlapCollector collector(&found->m_handles, out, max);
    found->m_system.GetBroadPhaseQuery().CollideAABox(JPH::AABox(vec(minX, minY, minZ), vec(maxX, maxY, maxZ)), collector, JPH::BroadPhaseLayerFilter(),
                                                      LayerFilter(mask));
    return collector.m_count;
}

int fried_jph_contact_events(int world, int *out, int max)
{
    World *found = s_worlds.get(world);
    if (!found)
    {
        return 0;
    }
    std::vector<int> &events = found->m_listener.m_events;
    int count = std::min((int)(events.size() / 3), max / 3);
    for (int index = 0; index < count * 3; ++index)
    {
        out[index] = events[index];
    }
    events.clear();
    return count;
}
