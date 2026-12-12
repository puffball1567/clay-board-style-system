/* SPDX-License-Identifier: Apache-2.0 */

#include <stddef.h>
#include <stdint.h>
#include <bgfx/c99/bgfx.h>

#include <string.h>

static uint32_t cbss_instance_bind_count;
static uint32_t cbss_dynamic_instance_bind_count;
static uint32_t cbss_last_instance_start;
static uint32_t cbss_last_instance_count;
static bool cbss_initialized;
static uint32_t cbss_shutdown_count;
static uint32_t cbss_frame_count;
static uint8_t cbss_last_frame_flags;
static uint32_t cbss_touch_count;
static uint32_t cbss_reset_count;
static uint32_t cbss_submit_count;
static uint32_t cbss_dispatch_count;
static uint32_t cbss_view_rect_count;
static uint32_t cbss_sequential_view_count;
static uint32_t cbss_reset_view_count;
static uint32_t cbss_view_scissor_count;
static uint32_t cbss_view_clear_count;
static uint32_t cbss_view_frame_buffer_count;
static uint32_t cbss_vertex_bind_count;
static uint32_t cbss_index_bind_count;
static uint32_t cbss_state_count;
static uint32_t cbss_uniform_create_count;
static uint32_t cbss_uniform_destroy_count;
static uint32_t cbss_uniform_set_count;
static uint32_t cbss_texture_bind_count;
static uint32_t cbss_image_bind_count;
static uint32_t cbss_compute_index_bind_count;
static uint32_t cbss_compute_dynamic_index_bind_count;
static uint8_t cbss_last_compute_buffer_stage;
static bgfx_access_t cbss_last_compute_buffer_access;
static uint32_t cbss_blit_count;
static uint32_t cbss_readback_count;
static uint32_t cbss_buffer_blit_count;
static uint32_t cbss_buffer_readback_count;
static uint32_t cbss_last_buffer_blit_source_offset;
static uint32_t cbss_last_buffer_blit_destination_offset;
static uint32_t cbss_last_buffer_blit_bytes;
static uint32_t cbss_last_buffer_readback_offset;
static uint32_t cbss_last_buffer_readback_bytes;
static uint32_t cbss_last_sampler_flags;
static bgfx_access_t cbss_last_image_access;
static bgfx_view_id_t cbss_last_view_id;
static uint64_t cbss_last_state;
static uint32_t cbss_program_destroy_count;
static uint32_t cbss_graphics_program_create_count;
static uint32_t cbss_compute_program_create_count;
static uint32_t cbss_shader_destroy_count;
static uint32_t cbss_shader_create_count;
static uint32_t cbss_shader_name_count;
static uint32_t cbss_shader_data_bytes;
static uint32_t cbss_texture_create_count;
static uint32_t cbss_texture_destroy_count;
static uint32_t cbss_texture_name_count;
static uint32_t cbss_texture_data_bytes;
static uint32_t cbss_texture_update_count;
static uint32_t cbss_texture_update_data_bytes;
static uint16_t cbss_texture_update_x;
static uint16_t cbss_texture_update_y;
static uint16_t cbss_texture_update_width;
static uint16_t cbss_texture_update_height;
static uint16_t cbss_texture_update_pitch;
static uint32_t cbss_memory_alloc_count;
static uint32_t cbss_memory_copy_count;
static bool cbss_fail_memory_alloc;
static uint32_t cbss_vertex_buffer_create_count;
static uint32_t cbss_vertex_buffer_destroy_count;
static uint32_t cbss_index_buffer_create_count;
static uint32_t cbss_index_buffer_destroy_count;
static uint32_t cbss_dynamic_vertex_buffer_create_count;
static uint32_t cbss_dynamic_vertex_buffer_destroy_count;
static uint32_t cbss_dynamic_index_buffer_create_count;
static uint32_t cbss_dynamic_index_buffer_destroy_count;
static uint32_t cbss_dynamic_vertex_buffer_update_count;
static uint32_t cbss_dynamic_index_buffer_update_count;
static uint32_t cbss_buffer_name_count;
static uint32_t cbss_last_buffer_data_bytes;
static uint32_t cbss_last_buffer_update_start;
static uint16_t cbss_last_buffer_flags;
static uint16_t cbss_last_vertex_stride;
static uint32_t cbss_frame_buffer_create_count;
static uint32_t cbss_frame_buffer_destroy_count;
static uint32_t cbss_frame_buffer_name_count;
static uint32_t cbss_get_texture_count;
static uint16_t cbss_get_texture_frame_buffer;
static uint8_t cbss_get_texture_attachment;
static bool cbss_fail_get_texture;
static uint16_t cbss_frame_buffer_width;
static uint16_t cbss_frame_buffer_height;
static uint64_t cbss_frame_buffer_flags;
static bgfx_texture_format_t cbss_frame_buffer_format;
static uint16_t cbss_texture_width;
static uint16_t cbss_texture_height;
static uint64_t cbss_texture_flags;
static bgfx_texture_format_t cbss_texture_format;
static uint32_t cbss_width;
static uint32_t cbss_height;
static uint64_t cbss_init_capabilities;
static bgfx_memory_t cbss_texture_memory;
static uint8_t cbss_texture_memory_data[256 * 1024];

void bgfx_init_ctor(bgfx_init_t* init)
{
    memset(init, 0, sizeof(*init));
    init->type = BGFX_RENDERER_TYPE_COUNT;
    init->vendorId = BGFX_PCI_ID_NONE;
    init->swapChain.formatColor = BGFX_TEXTURE_FORMAT_BGRA8;
    init->swapChain.formatDepthStencil = BGFX_TEXTURE_FORMAT_D24S8;
    init->swapChain.depth.idx = UINT16_MAX;
    init->swapChain.numBackBuffers = 2;
}

bool bgfx_init(const bgfx_init_t* init)
{
    if (NULL == init || cbss_initialized || 0 == init->swapChain.width
        || 0 == init->swapChain.height
        || BGFX_TEXTURE_FORMAT_BGRA8 != init->swapChain.formatColor
        || BGFX_TEXTURE_FORMAT_D24S8 != init->swapChain.formatDepthStencil
        || 2 != init->swapChain.numBackBuffers)
    {
        return false;
    }
    cbss_initialized = true;
    cbss_width = init->swapChain.width;
    cbss_height = init->swapChain.height;
    cbss_init_capabilities = init->capabilities;
    return true;
}

void bgfx_shutdown(void)
{
    cbss_initialized = false;
    ++cbss_shutdown_count;
}

const char* bgfx_get_renderer_name(bgfx_renderer_type_t type)
{
    (void)type;
    return "CBSS bgfx stub";
}

bgfx_renderer_type_t bgfx_get_renderer_type(void)
{
    return BGFX_RENDERER_TYPE_NOOP;
}

const bgfx_caps_t* bgfx_get_caps(void)
{
    static bgfx_caps_t caps;
    memset(&caps, 0, sizeof(caps));
    caps.rendererType = BGFX_RENDERER_TYPE_NOOP;
    caps.supported = BGFX_CAPS_COMPUTE;
    caps.homogeneousDepth = true;
    caps.limits.maxBlits = 1024;
    caps.limits.maxTextureSize = 16384;
    return &caps;
}

uint32_t bgfx_frame(uint8_t flags)
{
    cbss_last_frame_flags = flags;
    return ++cbss_frame_count;
}

void bgfx_touch(bgfx_view_id_t id)
{
    (void)id;
    ++cbss_touch_count;
}

void bgfx_reset(uint32_t flags, const bgfx_swap_chain_t* swap_chain)
{
    (void)flags;
    ++cbss_reset_count;
    if (NULL != swap_chain)
    {
        cbss_width = swap_chain->width;
        cbss_height = swap_chain->height;
    }
}

void bgfx_set_debug(uint32_t debug, bgfx_frame_buffer_handle_t handle,
                    uint8_t scale)
{
    (void)debug;
    (void)handle;
    (void)scale;
}

bgfx_vertex_layout_t* bgfx_vertex_layout_begin(
    bgfx_vertex_layout_t* layout, bgfx_renderer_type_t renderer_type)
{
    (void)renderer_type;
    if (NULL != layout)
    {
        memset(layout, 0, sizeof(*layout));
    }
    return layout;
}

bgfx_vertex_layout_t* bgfx_vertex_layout_add(
    bgfx_vertex_layout_t* layout, bgfx_attrib_t attrib, uint8_t num,
    bgfx_attrib_type_t type, bool normalized, bool as_int)
{
    (void)normalized;
    (void)as_int;
    if (NULL == layout || attrib >= BGFX_ATTRIB_COUNT || num < 1 || num > 4)
    {
        return layout;
    }
    uint16_t component_size = 0;
    switch (type)
    {
    case BGFX_ATTRIB_TYPE_UINT8: component_size = 1; break;
    case BGFX_ATTRIB_TYPE_INT16:
    case BGFX_ATTRIB_TYPE_HALF: component_size = 2; break;
    case BGFX_ATTRIB_TYPE_FLOAT: component_size = 4; break;
    default: return layout;
    }
    layout->offset[attrib] = layout->stride;
    layout->attributes[attrib] = 1;
    layout->stride = (uint16_t)(layout->stride + component_size * num);
    return layout;
}

void bgfx_vertex_layout_end(bgfx_vertex_layout_t* layout)
{
    (void)layout;
}

const bgfx_memory_t* bgfx_alloc(uint32_t size)
{
    ++cbss_memory_alloc_count;
    if (cbss_fail_memory_alloc || 0 == size
        || size > sizeof(cbss_texture_memory_data))
    {
        return NULL;
    }
    cbss_texture_memory.data = cbss_texture_memory_data;
    cbss_texture_memory.size = size;
    return &cbss_texture_memory;
}

const bgfx_memory_t* bgfx_copy(const void* data, uint32_t size)
{
    ++cbss_memory_copy_count;
    if (NULL == data || 0 == size || size > sizeof(cbss_texture_memory_data))
    {
        return NULL;
    }
    memcpy(cbss_texture_memory_data, data, size);
    cbss_texture_memory.data = cbss_texture_memory_data;
    cbss_texture_memory.size = size;
    return &cbss_texture_memory;
}

bgfx_texture_handle_t bgfx_create_texture_2d(
    uint16_t width, uint16_t height, bool has_mips, uint16_t num_layers,
    bgfx_texture_format_t format, uint64_t flags, const bgfx_memory_t* memory,
    uint64_t external)
{
    (void)has_mips;
    (void)external;
    bgfx_texture_handle_t handle = { UINT16_MAX };
    if (!cbss_initialized || 0 == width || 0 == height || 1 != num_layers)
    {
        return handle;
    }
    ++cbss_texture_create_count;
    cbss_texture_width = width;
    cbss_texture_height = height;
    cbss_texture_format = format;
    cbss_texture_flags = flags;
    cbss_texture_data_bytes = NULL == memory ? 0 : memory->size;
    handle.idx = (uint16_t)(30 + cbss_texture_create_count);
    return handle;
}

bool bgfx_is_texture_valid(
    uint16_t depth, bool cube_map, uint16_t num_layers,
    bgfx_texture_format_t format, uint64_t flags)
{
    return 1 == depth && !cube_map && 1 == num_layers
        && format < BGFX_TEXTURE_FORMAT_COUNT
        && 0 == ((flags & BGFX_TEXTURE_RT_MASK)
            && (flags & BGFX_TEXTURE_READ_BACK));
}

void bgfx_set_texture_name(bgfx_texture_handle_t handle, const char* name,
                           int32_t len)
{
    if (UINT16_MAX != handle.idx && NULL != name && len > 0)
    {
        ++cbss_texture_name_count;
    }
}

void bgfx_destroy_texture(bgfx_texture_handle_t handle)
{
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_texture_destroy_count;
    }
}

void bgfx_update_texture_2d(
    bgfx_texture_handle_t handle, uint16_t layer, uint8_t mip, uint16_t x,
    uint16_t y, uint16_t width, uint16_t height, const bgfx_memory_t* memory,
    uint16_t pitch)
{
    if (UINT16_MAX == handle.idx || 0 != layer || 0 != mip || 0 == width
        || 0 == height || NULL == memory)
    {
        return;
    }
    ++cbss_texture_update_count;
    cbss_texture_update_data_bytes = memory->size;
    cbss_texture_update_x = x;
    cbss_texture_update_y = y;
    cbss_texture_update_width = width;
    cbss_texture_update_height = height;
    cbss_texture_update_pitch = pitch;
}

bgfx_vertex_buffer_handle_t bgfx_create_vertex_buffer(
    const bgfx_memory_t* memory, const bgfx_vertex_layout_t* layout,
    uint16_t flags)
{
    bgfx_vertex_buffer_handle_t handle = { UINT16_MAX };
    if (!cbss_initialized || NULL == memory || NULL == layout
        || 0 == layout->stride)
    {
        return handle;
    }
    ++cbss_vertex_buffer_create_count;
    cbss_last_buffer_data_bytes = memory->size;
    cbss_last_buffer_flags = flags;
    cbss_last_vertex_stride = layout->stride;
    handle.idx = (uint16_t)(100 + cbss_vertex_buffer_create_count);
    return handle;
}

void bgfx_set_vertex_buffer_name(bgfx_vertex_buffer_handle_t handle,
                                 const char* name, int32_t len)
{
    if (UINT16_MAX != handle.idx && NULL != name && len > 0)
    {
        ++cbss_buffer_name_count;
    }
}

void bgfx_destroy_vertex_buffer(bgfx_vertex_buffer_handle_t handle)
{
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_vertex_buffer_destroy_count;
    }
}

bgfx_index_buffer_handle_t bgfx_create_index_buffer(
    const bgfx_memory_t* memory, uint16_t flags)
{
    bgfx_index_buffer_handle_t handle = { UINT16_MAX };
    if (!cbss_initialized || NULL == memory)
    {
        return handle;
    }
    ++cbss_index_buffer_create_count;
    cbss_last_buffer_data_bytes = memory->size;
    cbss_last_buffer_flags = flags;
    handle.idx = (uint16_t)(120 + cbss_index_buffer_create_count);
    return handle;
}

void bgfx_set_index_buffer_name(bgfx_index_buffer_handle_t handle,
                                const char* name, int32_t len)
{
    if (UINT16_MAX != handle.idx && NULL != name && len > 0)
    {
        ++cbss_buffer_name_count;
    }
}

void bgfx_destroy_index_buffer(bgfx_index_buffer_handle_t handle)
{
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_index_buffer_destroy_count;
    }
}

bgfx_dynamic_vertex_buffer_handle_t bgfx_create_dynamic_vertex_buffer(
    uint32_t num, const bgfx_vertex_layout_t* layout, uint16_t flags)
{
    bgfx_dynamic_vertex_buffer_handle_t handle = { UINT16_MAX };
    if (!cbss_initialized || 0 == num || NULL == layout || 0 == layout->stride)
    {
        return handle;
    }
    ++cbss_dynamic_vertex_buffer_create_count;
    cbss_last_buffer_data_bytes = num * layout->stride;
    cbss_last_buffer_flags = flags;
    cbss_last_vertex_stride = layout->stride;
    handle.idx = (uint16_t)(140 + cbss_dynamic_vertex_buffer_create_count);
    return handle;
}

bgfx_dynamic_vertex_buffer_handle_t bgfx_create_dynamic_vertex_buffer_mem(
    const bgfx_memory_t* memory, const bgfx_vertex_layout_t* layout,
    uint16_t flags)
{
    bgfx_dynamic_vertex_buffer_handle_t handle = { UINT16_MAX };
    if (!cbss_initialized || NULL == memory || NULL == layout
        || 0 == layout->stride)
    {
        return handle;
    }
    ++cbss_dynamic_vertex_buffer_create_count;
    cbss_last_buffer_data_bytes = memory->size;
    cbss_last_buffer_flags = flags;
    cbss_last_vertex_stride = layout->stride;
    handle.idx = (uint16_t)(140 + cbss_dynamic_vertex_buffer_create_count);
    return handle;
}

void bgfx_update_dynamic_vertex_buffer(
    bgfx_dynamic_vertex_buffer_handle_t handle, uint32_t start_vertex,
    const bgfx_memory_t* memory)
{
    if (UINT16_MAX != handle.idx && NULL != memory)
    {
        ++cbss_dynamic_vertex_buffer_update_count;
        cbss_last_buffer_update_start = start_vertex;
        cbss_last_buffer_data_bytes = memory->size;
    }
}

void bgfx_destroy_dynamic_vertex_buffer(
    bgfx_dynamic_vertex_buffer_handle_t handle)
{
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_dynamic_vertex_buffer_destroy_count;
    }
}

bgfx_dynamic_index_buffer_handle_t bgfx_create_dynamic_index_buffer(
    uint32_t num, uint16_t flags)
{
    bgfx_dynamic_index_buffer_handle_t handle = { UINT16_MAX };
    if (!cbss_initialized || 0 == num)
    {
        return handle;
    }
    ++cbss_dynamic_index_buffer_create_count;
    cbss_last_buffer_data_bytes = num * ((flags & BGFX_BUFFER_INDEX32) ? 4 : 2);
    cbss_last_buffer_flags = flags;
    handle.idx = (uint16_t)(160 + cbss_dynamic_index_buffer_create_count);
    return handle;
}

bgfx_dynamic_index_buffer_handle_t bgfx_create_dynamic_index_buffer_mem(
    const bgfx_memory_t* memory, uint16_t flags)
{
    bgfx_dynamic_index_buffer_handle_t handle = { UINT16_MAX };
    if (!cbss_initialized || NULL == memory)
    {
        return handle;
    }
    ++cbss_dynamic_index_buffer_create_count;
    cbss_last_buffer_data_bytes = memory->size;
    cbss_last_buffer_flags = flags;
    handle.idx = (uint16_t)(160 + cbss_dynamic_index_buffer_create_count);
    return handle;
}

void bgfx_update_dynamic_index_buffer(
    bgfx_dynamic_index_buffer_handle_t handle, uint32_t start_index,
    const bgfx_memory_t* memory)
{
    if (UINT16_MAX != handle.idx && NULL != memory)
    {
        ++cbss_dynamic_index_buffer_update_count;
        cbss_last_buffer_update_start = start_index;
        cbss_last_buffer_data_bytes = memory->size;
    }
}

void bgfx_destroy_dynamic_index_buffer(bgfx_dynamic_index_buffer_handle_t handle)
{
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_dynamic_index_buffer_destroy_count;
    }
}

bgfx_frame_buffer_handle_t bgfx_create_frame_buffer(
    uint16_t width, uint16_t height, bgfx_texture_format_t format,
    uint64_t texture_flags)
{
    bgfx_frame_buffer_handle_t handle = { UINT16_MAX };
    if (!cbss_initialized || 0 == width || 0 == height
        || BGFX_TEXTURE_FORMAT_COUNT == format
        || 0 == (texture_flags & BGFX_TEXTURE_RT))
    {
        return handle;
    }
    ++cbss_frame_buffer_create_count;
    cbss_frame_buffer_width = width;
    cbss_frame_buffer_height = height;
    cbss_frame_buffer_format = format;
    cbss_frame_buffer_flags = texture_flags;
    handle.idx = (uint16_t)(180 + cbss_frame_buffer_create_count);
    return handle;
}

bgfx_frame_buffer_handle_t bgfx_create_frame_buffer_from_handles(
    uint8_t num, const bgfx_texture_handle_t* handles, bool destroy_texture)
{
    (void)destroy_texture;
    bgfx_frame_buffer_handle_t handle = { UINT16_MAX };
    if (cbss_initialized && num == 1 && handles != NULL &&
        handles[0].idx != UINT16_MAX)
    {
        ++cbss_frame_buffer_create_count;
        handle.idx = (uint16_t)(180 + cbss_frame_buffer_create_count);
    }
    return handle;
}

void bgfx_set_frame_buffer_name(bgfx_frame_buffer_handle_t handle,
                                const char* name, int32_t len)
{
    if (UINT16_MAX != handle.idx && NULL != name && len > 0)
    {
        ++cbss_frame_buffer_name_count;
    }
}

void bgfx_destroy_frame_buffer(bgfx_frame_buffer_handle_t handle)
{
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_frame_buffer_destroy_count;
    }
}

bgfx_texture_handle_t bgfx_get_texture(bgfx_frame_buffer_handle_t handle,
                                       uint8_t attachment)
{
    bgfx_texture_handle_t texture = { UINT16_MAX };
    ++cbss_get_texture_count;
    cbss_get_texture_frame_buffer = handle.idx;
    cbss_get_texture_attachment = attachment;
    if (!cbss_fail_get_texture && UINT16_MAX != handle.idx && 0 == attachment)
    {
        texture.idx = (uint16_t)(handle.idx + 1000);
    }
    return texture;
}

bgfx_shader_handle_t bgfx_create_shader(const bgfx_memory_t* memory)
{
    bgfx_shader_handle_t handle = { UINT16_MAX };
    if (NULL != memory && NULL != memory->data && 0 != memory->size)
    {
        ++cbss_shader_create_count;
        cbss_shader_data_bytes = memory->size;
        handle.idx = (uint16_t)(200 + cbss_shader_create_count);
    }
    return handle;
}

void bgfx_set_shader_name(bgfx_shader_handle_t handle, const char* name,
                          int32_t len)
{
    if (UINT16_MAX != handle.idx && NULL != name && len > 0)
    {
        ++cbss_shader_name_count;
    }
}

void bgfx_destroy_shader(bgfx_shader_handle_t handle)
{
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_shader_destroy_count;
    }
}

bgfx_program_handle_t bgfx_create_program(bgfx_shader_handle_t vertex,
                                          bgfx_shader_handle_t fragment,
                                          bool destroy_shaders)
{
    (void)destroy_shaders;
    bgfx_program_handle_t handle = { UINT16_MAX };
    if (UINT16_MAX != vertex.idx && UINT16_MAX != fragment.idx)
    {
        ++cbss_graphics_program_create_count;
        handle.idx = (uint16_t)(220 + cbss_graphics_program_create_count);
    }
    return handle;
}

bgfx_program_handle_t bgfx_create_compute_program(bgfx_shader_handle_t shader,
                                                  bool destroy_shader)
{
    (void)destroy_shader;
    bgfx_program_handle_t handle = { UINT16_MAX };
    if (UINT16_MAX != shader.idx)
    {
        ++cbss_compute_program_create_count;
        handle.idx = (uint16_t)(240 + cbss_compute_program_create_count);
    }
    return handle;
}

void bgfx_destroy_program(bgfx_program_handle_t handle)
{
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_program_destroy_count;
    }
}

bgfx_uniform_handle_t bgfx_create_uniform(const char* name,
                                          bgfx_uniform_type_t type,
                                          uint16_t num)
{
    bgfx_uniform_handle_t handle = { UINT16_MAX };
    if (cbss_initialized && NULL != name && '\0' != name[0]
        && type < BGFX_UNIFORM_TYPE_COUNT && 0 != num)
    {
        ++cbss_uniform_create_count;
        handle.idx = (uint16_t)(260 + cbss_uniform_create_count);
    }
    return handle;
}

void bgfx_destroy_uniform(bgfx_uniform_handle_t handle)
{
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_uniform_destroy_count;
    }
}

void bgfx_set_uniform(bgfx_uniform_handle_t handle, const void* value,
                      uint16_t num)
{
    if (UINT16_MAX != handle.idx && NULL != value && 0 != num)
    {
        ++cbss_uniform_set_count;
    }
}

void bgfx_set_texture(uint8_t stage, bgfx_uniform_handle_t sampler,
                      bgfx_texture_handle_t texture, uint32_t flags)
{
    (void)stage;
    if (UINT16_MAX != sampler.idx && UINT16_MAX != texture.idx)
    {
        ++cbss_texture_bind_count;
        cbss_last_sampler_flags = flags;
    }
}

void bgfx_set_image(uint8_t stage, bgfx_texture_handle_t texture, uint8_t mip,
                    bgfx_access_t access, bgfx_texture_format_t format)
{
    (void)stage;
    (void)mip;
    (void)format;
    if (UINT16_MAX != texture.idx)
    {
        ++cbss_image_bind_count;
        cbss_last_image_access = access;
    }
}

void bgfx_set_compute_index_buffer(
    uint8_t stage, bgfx_index_buffer_handle_t handle, bgfx_access_t access)
{
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_compute_index_bind_count;
        cbss_last_compute_buffer_stage = stage;
        cbss_last_compute_buffer_access = access;
    }
}

void bgfx_set_compute_dynamic_index_buffer(
    uint8_t stage, bgfx_dynamic_index_buffer_handle_t handle,
    bgfx_access_t access)
{
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_compute_dynamic_index_bind_count;
        cbss_last_compute_buffer_stage = stage;
        cbss_last_compute_buffer_access = access;
    }
}

void bgfx_set_view_rect(bgfx_view_id_t id, int16_t x, int16_t y,
                        uint16_t width, uint16_t height)
{
    (void)x;
    (void)y;
    (void)width;
    (void)height;
    cbss_last_view_id = id;
    ++cbss_view_rect_count;
}

void bgfx_set_view_mode(bgfx_view_id_t id, bgfx_view_mode_t mode)
{
    (void)id;
    if (BGFX_VIEW_MODE_SEQUENTIAL == mode)
    {
        ++cbss_sequential_view_count;
    }
}

void bgfx_reset_view(bgfx_view_id_t id)
{
    (void)id;
    ++cbss_reset_view_count;
}

void bgfx_set_view_scissor(bgfx_view_id_t id, uint16_t x, uint16_t y,
                           uint16_t width, uint16_t height)
{
    (void)id;
    (void)x;
    (void)y;
    (void)width;
    (void)height;
    ++cbss_view_scissor_count;
}

void bgfx_set_view_clear(bgfx_view_id_t id, uint16_t flags, uint32_t rgba,
                         float depth, uint8_t stencil)
{
    (void)id;
    (void)flags;
    (void)rgba;
    (void)depth;
    (void)stencil;
    ++cbss_view_clear_count;
}

void bgfx_set_view_frame_buffer(bgfx_view_id_t id,
                                bgfx_frame_buffer_handle_t handle)
{
    (void)id;
    (void)handle;
    ++cbss_view_frame_buffer_count;
}

void bgfx_set_vertex_buffer(uint8_t stream,
                            bgfx_vertex_buffer_handle_t handle,
                            uint32_t start_vertex, uint32_t num_vertices)
{
    (void)stream;
    (void)start_vertex;
    (void)num_vertices;
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_vertex_bind_count;
    }
}

void bgfx_set_dynamic_vertex_buffer(
    uint8_t stream, bgfx_dynamic_vertex_buffer_handle_t handle,
    uint32_t start_vertex, uint32_t num_vertices)
{
    (void)stream;
    (void)start_vertex;
    (void)num_vertices;
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_vertex_bind_count;
    }
}

void bgfx_set_index_buffer(bgfx_index_buffer_handle_t handle,
                           uint32_t first_index, uint32_t num_indices)
{
    (void)first_index;
    (void)num_indices;
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_index_bind_count;
    }
}

void bgfx_set_dynamic_index_buffer(
    bgfx_dynamic_index_buffer_handle_t handle, uint32_t first_index,
    uint32_t num_indices)
{
    (void)first_index;
    (void)num_indices;
    if (UINT16_MAX != handle.idx)
    {
        ++cbss_index_bind_count;
    }
}

void bgfx_set_state(uint64_t state, uint32_t rgba)
{
    (void)rgba;
    cbss_last_state = state;
    ++cbss_state_count;
}

void bgfx_submit(bgfx_view_id_t id, bgfx_program_handle_t program,
                 uint32_t depth, uint8_t flags)
{
    (void)id;
    (void)depth;
    (void)flags;
    if (UINT16_MAX != program.idx)
    {
        ++cbss_submit_count;
    }
}

void bgfx_dispatch(bgfx_view_id_t id, bgfx_program_handle_t program,
                   uint32_t num_x, uint32_t num_y, uint32_t num_z,
                   uint8_t flags)
{
    (void)id;
    (void)num_x;
    (void)num_y;
    (void)num_z;
    (void)flags;
    if (UINT16_MAX != program.idx)
    {
        ++cbss_dispatch_count;
    }
}

void bgfx_texture_region_init(bgfx_texture_region_t* region,
                              bgfx_texture_handle_t handle, uint16_t x,
                              uint16_t y, uint16_t width, uint16_t height)
{
    if (NULL == region)
    {
        return;
    }
    memset(region, 0, sizeof(*region));
    region->handle = handle;
    region->x = x;
    region->y = y;
    region->width = width;
    region->height = height;
}

void bgfx_buffer_region_init_buffer(bgfx_buffer_region_t* region,
                                    bgfx_buffer_handle_t handle,
                                    uint32_t offset, uint32_t size)
{
    if (NULL == region)
    {
        return;
    }
    memset(region, 0, sizeof(*region));
    region->handle = handle;
    region->offset = offset;
    region->size = size;
}

void bgfx_blit(bgfx_view_id_t id, const bgfx_texture_region_t* dst,
               const bgfx_texture_region_t* src)
{
    if (NULL != dst && NULL != src && UINT16_MAX != dst->handle.idx
        && UINT16_MAX != src->handle.idx && 0 != src->width
        && 0 != src->height)
    {
        cbss_last_view_id = id;
        ++cbss_blit_count;
    }
}

void bgfx_blit_buffer(bgfx_view_id_t id, const bgfx_buffer_region_t* dst,
                      const bgfx_buffer_region_t* src)
{
    if (NULL != dst && NULL != src && UINT16_MAX != dst->handle.idx
        && UINT16_MAX != src->handle.idx && 0 != src->size)
    {
        cbss_last_view_id = id;
        cbss_last_buffer_blit_source_offset = src->offset;
        cbss_last_buffer_blit_destination_offset = dst->offset;
        cbss_last_buffer_blit_bytes = src->size;
        ++cbss_buffer_blit_count;
    }
}

uint32_t bgfx_read_texture(const bgfx_texture_region_t* src, void* data)
{
    if (NULL == src || UINT16_MAX == src->handle.idx || NULL == data)
    {
        return 0;
    }
    uint32_t channels = BGFX_TEXTURE_FORMAT_R8 == cbss_texture_format ? 1 : 4;
    uint32_t bytes = (uint32_t)cbss_texture_width
        * (uint32_t)cbss_texture_height * channels;
    uint8_t* output = (uint8_t*)data;
    for (uint32_t index = 0; index < bytes; ++index)
    {
        output[index] = (uint8_t)(index % 251);
    }
    ++cbss_readback_count;
    return cbss_frame_count + 1;
}

uint32_t bgfx_read_buffer(const bgfx_buffer_region_t* src, void* data)
{
    if (NULL == src || UINT16_MAX == src->handle.idx || NULL == data
        || 0 == src->size)
    {
        return 0;
    }
    uint8_t* output = (uint8_t*)data;
    for (uint32_t index = 0; index < src->size; ++index)
    {
        output[index] = (uint8_t)((src->offset + index) % 251);
    }
    cbss_last_buffer_readback_offset = src->offset;
    cbss_last_buffer_readback_bytes = src->size;
    ++cbss_buffer_readback_count;
    return cbss_frame_count + 1;
}

void cbss_bgfx_stub_reset_counters(void)
{
    cbss_instance_bind_count = 0;
    cbss_dynamic_instance_bind_count = 0;
    cbss_last_instance_start = 0;
    cbss_last_instance_count = 0;
    cbss_shutdown_count = 0;
    cbss_frame_count = 0;
    cbss_last_frame_flags = 0;
    cbss_touch_count = 0;
    cbss_reset_count = 0;
    cbss_init_capabilities = 0;
    cbss_submit_count = 0;
    cbss_dispatch_count = 0;
    cbss_view_rect_count = 0;
    cbss_sequential_view_count = 0;
    cbss_reset_view_count = 0;
    cbss_view_scissor_count = 0;
    cbss_view_clear_count = 0;
    cbss_view_frame_buffer_count = 0;
    cbss_vertex_bind_count = 0;
    cbss_index_bind_count = 0;
    cbss_state_count = 0;
    cbss_uniform_create_count = 0;
    cbss_uniform_destroy_count = 0;
    cbss_uniform_set_count = 0;
    cbss_texture_bind_count = 0;
    cbss_image_bind_count = 0;
    cbss_compute_index_bind_count = 0;
    cbss_compute_dynamic_index_bind_count = 0;
    cbss_last_compute_buffer_stage = 0;
    cbss_last_compute_buffer_access = BGFX_ACCESS_COUNT;
    cbss_blit_count = 0;
    cbss_readback_count = 0;
    cbss_buffer_blit_count = 0;
    cbss_buffer_readback_count = 0;
    cbss_last_buffer_blit_source_offset = 0;
    cbss_last_buffer_blit_destination_offset = 0;
    cbss_last_buffer_blit_bytes = 0;
    cbss_last_buffer_readback_offset = 0;
    cbss_last_buffer_readback_bytes = 0;
    cbss_last_sampler_flags = 0;
    cbss_last_image_access = BGFX_ACCESS_COUNT;
    cbss_last_view_id = 0;
    cbss_last_state = 0;
    cbss_program_destroy_count = 0;
    cbss_graphics_program_create_count = 0;
    cbss_compute_program_create_count = 0;
    cbss_shader_destroy_count = 0;
    cbss_shader_create_count = 0;
    cbss_shader_name_count = 0;
    cbss_shader_data_bytes = 0;
    cbss_texture_create_count = 0;
    cbss_texture_destroy_count = 0;
    cbss_texture_name_count = 0;
    cbss_texture_data_bytes = 0;
    cbss_texture_update_count = 0;
    cbss_texture_update_data_bytes = 0;
    cbss_texture_update_x = 0;
    cbss_texture_update_y = 0;
    cbss_texture_update_width = 0;
    cbss_texture_update_height = 0;
    cbss_texture_update_pitch = 0;
    cbss_memory_alloc_count = 0;
    cbss_memory_copy_count = 0;
    cbss_fail_memory_alloc = false;
    cbss_texture_width = 0;
    cbss_texture_height = 0;
    cbss_texture_flags = 0;
    cbss_texture_format = BGFX_TEXTURE_FORMAT_COUNT;
    cbss_vertex_buffer_create_count = 0;
    cbss_vertex_buffer_destroy_count = 0;
    cbss_index_buffer_create_count = 0;
    cbss_index_buffer_destroy_count = 0;
    cbss_dynamic_vertex_buffer_create_count = 0;
    cbss_dynamic_vertex_buffer_destroy_count = 0;
    cbss_dynamic_index_buffer_create_count = 0;
    cbss_dynamic_index_buffer_destroy_count = 0;
    cbss_dynamic_vertex_buffer_update_count = 0;
    cbss_dynamic_index_buffer_update_count = 0;
    cbss_buffer_name_count = 0;
    cbss_last_buffer_data_bytes = 0;
    cbss_last_buffer_update_start = 0;
    cbss_last_buffer_flags = 0;
    cbss_last_vertex_stride = 0;
    cbss_frame_buffer_create_count = 0;
    cbss_frame_buffer_destroy_count = 0;
    cbss_frame_buffer_name_count = 0;
    cbss_get_texture_count = 0;
    cbss_get_texture_frame_buffer = UINT16_MAX;
    cbss_get_texture_attachment = UINT8_MAX;
    cbss_fail_get_texture = false;
    cbss_frame_buffer_width = 0;
    cbss_frame_buffer_height = 0;
    cbss_frame_buffer_flags = 0;
    cbss_frame_buffer_format = BGFX_TEXTURE_FORMAT_COUNT;
}

uint32_t cbss_bgfx_stub_shutdown_count(void) { return cbss_shutdown_count; }
uint32_t cbss_bgfx_stub_frame_count(void) { return cbss_frame_count; }
void cbss_bgfx_stub_set_frame_count(uint32_t count) { cbss_frame_count = count; }
uint8_t cbss_bgfx_stub_last_frame_flags(void) { return cbss_last_frame_flags; }
uint32_t cbss_bgfx_stub_touch_count(void) { return cbss_touch_count; }
uint32_t cbss_bgfx_stub_reset_count(void) { return cbss_reset_count; }
uint32_t cbss_bgfx_stub_width(void) { return cbss_width; }
uint32_t cbss_bgfx_stub_height(void) { return cbss_height; }
uint32_t cbss_bgfx_stub_submit_count(void) { return cbss_submit_count; }
uint32_t cbss_bgfx_stub_dispatch_count(void) { return cbss_dispatch_count; }
uint32_t cbss_bgfx_stub_view_rect_count(void) { return cbss_view_rect_count; }
uint32_t cbss_bgfx_stub_sequential_view_count(void)
{
    return cbss_sequential_view_count;
}
uint32_t cbss_bgfx_stub_reset_view_count(void) { return cbss_reset_view_count; }
uint32_t cbss_bgfx_stub_view_scissor_count(void)
{
    return cbss_view_scissor_count;
}
uint32_t cbss_bgfx_stub_view_clear_count(void) { return cbss_view_clear_count; }
uint32_t cbss_bgfx_stub_view_frame_buffer_count(void)
{
    return cbss_view_frame_buffer_count;
}
uint32_t cbss_bgfx_stub_vertex_bind_count(void) { return cbss_vertex_bind_count; }
uint32_t cbss_bgfx_stub_index_bind_count(void) { return cbss_index_bind_count; }
uint32_t cbss_bgfx_stub_state_count(void) { return cbss_state_count; }
uint32_t cbss_bgfx_stub_uniform_create_count(void)
{
    return cbss_uniform_create_count;
}
uint32_t cbss_bgfx_stub_uniform_destroy_count(void)
{
    return cbss_uniform_destroy_count;
}
uint32_t cbss_bgfx_stub_uniform_set_count(void)
{
    return cbss_uniform_set_count;
}
uint32_t cbss_bgfx_stub_texture_bind_count(void)
{
    return cbss_texture_bind_count;
}
uint32_t cbss_bgfx_stub_image_bind_count(void)
{
    return cbss_image_bind_count;
}
uint32_t cbss_bgfx_stub_compute_index_bind_count(void)
{
    return cbss_compute_index_bind_count;
}
uint32_t cbss_bgfx_stub_compute_dynamic_index_bind_count(void)
{
    return cbss_compute_dynamic_index_bind_count;
}
uint8_t cbss_bgfx_stub_last_compute_buffer_stage(void)
{
    return cbss_last_compute_buffer_stage;
}
uint32_t cbss_bgfx_stub_last_compute_buffer_access(void)
{
    return (uint32_t)cbss_last_compute_buffer_access;
}
uint32_t cbss_bgfx_stub_blit_count(void) { return cbss_blit_count; }
uint32_t cbss_bgfx_stub_readback_count(void) { return cbss_readback_count; }
uint32_t cbss_bgfx_stub_buffer_blit_count(void)
{
    return cbss_buffer_blit_count;
}
uint32_t cbss_bgfx_stub_buffer_readback_count(void)
{
    return cbss_buffer_readback_count;
}
uint32_t cbss_bgfx_stub_last_buffer_blit_source_offset(void)
{
    return cbss_last_buffer_blit_source_offset;
}
uint32_t cbss_bgfx_stub_last_buffer_blit_destination_offset(void)
{
    return cbss_last_buffer_blit_destination_offset;
}
uint32_t cbss_bgfx_stub_last_buffer_blit_bytes(void)
{
    return cbss_last_buffer_blit_bytes;
}
uint32_t cbss_bgfx_stub_last_buffer_readback_offset(void)
{
    return cbss_last_buffer_readback_offset;
}
uint32_t cbss_bgfx_stub_last_buffer_readback_bytes(void)
{
    return cbss_last_buffer_readback_bytes;
}
uint32_t cbss_bgfx_stub_last_sampler_flags(void)
{
    return cbss_last_sampler_flags;
}
uint32_t cbss_bgfx_stub_last_image_access(void)
{
    return (uint32_t)cbss_last_image_access;
}
uint16_t cbss_bgfx_stub_last_view_id(void) { return cbss_last_view_id; }
uint64_t cbss_bgfx_stub_last_state(void) { return cbss_last_state; }
uint32_t cbss_bgfx_stub_program_destroy_count(void)
{
    return cbss_program_destroy_count;
}
uint32_t cbss_bgfx_stub_graphics_program_create_count(void)
{
    return cbss_graphics_program_create_count;
}
uint32_t cbss_bgfx_stub_compute_program_create_count(void)
{
    return cbss_compute_program_create_count;
}
uint32_t cbss_bgfx_stub_shader_destroy_count(void)
{
    return cbss_shader_destroy_count;
}
uint32_t cbss_bgfx_stub_shader_create_count(void)
{
    return cbss_shader_create_count;
}
uint32_t cbss_bgfx_stub_shader_name_count(void)
{
    return cbss_shader_name_count;
}
uint32_t cbss_bgfx_stub_shader_data_bytes(void)
{
    return cbss_shader_data_bytes;
}
uint32_t cbss_bgfx_stub_texture_create_count(void)
{
    return cbss_texture_create_count;
}
uint32_t cbss_bgfx_stub_texture_destroy_count(void)
{
    return cbss_texture_destroy_count;
}
uint32_t cbss_bgfx_stub_texture_name_count(void)
{
    return cbss_texture_name_count;
}
uint32_t cbss_bgfx_stub_texture_data_bytes(void)
{
    return cbss_texture_data_bytes;
}
uint32_t cbss_bgfx_stub_texture_update_count(void)
{
    return cbss_texture_update_count;
}
uint32_t cbss_bgfx_stub_texture_update_data_bytes(void)
{
    return cbss_texture_update_data_bytes;
}
uint16_t cbss_bgfx_stub_texture_update_x(void) { return cbss_texture_update_x; }
uint16_t cbss_bgfx_stub_texture_update_y(void) { return cbss_texture_update_y; }
uint16_t cbss_bgfx_stub_texture_update_width(void)
{
    return cbss_texture_update_width;
}
uint16_t cbss_bgfx_stub_texture_update_height(void)
{
    return cbss_texture_update_height;
}
uint16_t cbss_bgfx_stub_texture_update_pitch(void)
{
    return cbss_texture_update_pitch;
}
uint8_t cbss_bgfx_stub_texture_update_byte(uint32_t offset)
{
    return offset < cbss_texture_update_data_bytes
        ? cbss_texture_memory_data[offset] : 0;
}
uint32_t cbss_bgfx_stub_memory_alloc_count(void) { return cbss_memory_alloc_count; }
uint32_t cbss_bgfx_stub_memory_copy_count(void) { return cbss_memory_copy_count; }
void cbss_bgfx_stub_fail_memory_alloc(bool fail) { cbss_fail_memory_alloc = fail; }
uint16_t cbss_bgfx_stub_texture_width(void) { return cbss_texture_width; }
uint16_t cbss_bgfx_stub_texture_height(void) { return cbss_texture_height; }
uint64_t cbss_bgfx_stub_texture_flags(void) { return cbss_texture_flags; }
uint32_t cbss_bgfx_stub_texture_format(void)
{
    return (uint32_t)cbss_texture_format;
}
uint32_t cbss_bgfx_stub_vertex_buffer_create_count(void)
{
    return cbss_vertex_buffer_create_count;
}
uint32_t cbss_bgfx_stub_vertex_buffer_destroy_count(void)
{
    return cbss_vertex_buffer_destroy_count;
}
uint32_t cbss_bgfx_stub_index_buffer_create_count(void)
{
    return cbss_index_buffer_create_count;
}
uint32_t cbss_bgfx_stub_index_buffer_destroy_count(void)
{
    return cbss_index_buffer_destroy_count;
}
uint32_t cbss_bgfx_stub_dynamic_vertex_buffer_create_count(void)
{
    return cbss_dynamic_vertex_buffer_create_count;
}
uint32_t cbss_bgfx_stub_dynamic_vertex_buffer_destroy_count(void)
{
    return cbss_dynamic_vertex_buffer_destroy_count;
}
uint32_t cbss_bgfx_stub_dynamic_index_buffer_create_count(void)
{
    return cbss_dynamic_index_buffer_create_count;
}
uint32_t cbss_bgfx_stub_dynamic_index_buffer_destroy_count(void)
{
    return cbss_dynamic_index_buffer_destroy_count;
}
uint32_t cbss_bgfx_stub_dynamic_index_buffer_update_count(void)
{
    return cbss_dynamic_index_buffer_update_count;
}
uint32_t cbss_bgfx_stub_buffer_name_count(void)
{
    return cbss_buffer_name_count;
}
uint32_t cbss_bgfx_stub_last_buffer_data_bytes(void)
{
    return cbss_last_buffer_data_bytes;
}
uint32_t cbss_bgfx_stub_last_buffer_update_start(void)
{
    return cbss_last_buffer_update_start;
}
uint16_t cbss_bgfx_stub_last_buffer_flags(void)
{
    return cbss_last_buffer_flags;
}
uint16_t cbss_bgfx_stub_last_vertex_stride(void)
{
    return cbss_last_vertex_stride;
}
uint32_t cbss_bgfx_stub_frame_buffer_create_count(void)
{
    return cbss_frame_buffer_create_count;
}
uint32_t cbss_bgfx_stub_frame_buffer_destroy_count(void)
{
    return cbss_frame_buffer_destroy_count;
}
uint32_t cbss_bgfx_stub_frame_buffer_name_count(void)
{
    return cbss_frame_buffer_name_count;
}
uint32_t cbss_bgfx_stub_get_texture_count(void)
{
    return cbss_get_texture_count;
}
uint16_t cbss_bgfx_stub_get_texture_frame_buffer(void)
{
    return cbss_get_texture_frame_buffer;
}
uint8_t cbss_bgfx_stub_get_texture_attachment(void)
{
    return cbss_get_texture_attachment;
}
void cbss_bgfx_stub_fail_get_texture(bool value)
{
    cbss_fail_get_texture = value;
}
uint16_t cbss_bgfx_stub_frame_buffer_width(void)
{
    return cbss_frame_buffer_width;
}
uint16_t cbss_bgfx_stub_frame_buffer_height(void)
{
    return cbss_frame_buffer_height;
}
uint64_t cbss_bgfx_stub_frame_buffer_flags(void)
{
    return cbss_frame_buffer_flags;
}
uint32_t cbss_bgfx_stub_frame_buffer_format(void)
{
    return (uint32_t)cbss_frame_buffer_format;
}

uint64_t cbss_bgfx_stub_init_capabilities(void)
{
    return cbss_init_capabilities;
}

uint32_t cbss_bgfx_stub_instance_bind_count(void) { return cbss_instance_bind_count; }
uint32_t cbss_bgfx_stub_dynamic_instance_bind_count(void) { return cbss_dynamic_instance_bind_count; }
uint32_t cbss_bgfx_stub_last_instance_start(void) { return cbss_last_instance_start; }
uint32_t cbss_bgfx_stub_last_instance_count(void) { return cbss_last_instance_count; }
void bgfx_set_instance_data_from_vertex_buffer(bgfx_vertex_buffer_handle_t handle,
                                             uint32_t start, uint32_t num)
{
    (void)handle;
    ++cbss_instance_bind_count;
    cbss_last_instance_start = start;
    cbss_last_instance_count = num;
}
void bgfx_set_instance_data_from_dynamic_vertex_buffer(bgfx_dynamic_vertex_buffer_handle_t handle,
                                                     uint32_t start, uint32_t num)
{
    (void)handle;
    ++cbss_dynamic_instance_bind_count;
    cbss_last_instance_start = start;
    cbss_last_instance_count = num;
}
