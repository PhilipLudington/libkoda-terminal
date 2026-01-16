//! SDL3 GPU Zig bindings
//!
//! Provides Zig-friendly access to SDL3 GPU API for rendering.

const std = @import("std");

// Import SDL3 GPU types and functions via cImport
pub const c = @cImport({
    @cInclude("SDL3/SDL_gpu.h");
});

// Re-export commonly used types
pub const GPUDevice = c.SDL_GPUDevice;
pub const GPUBuffer = c.SDL_GPUBuffer;
pub const GPUTransferBuffer = c.SDL_GPUTransferBuffer;
pub const GPUTexture = c.SDL_GPUTexture;
pub const GPUSampler = c.SDL_GPUSampler;
pub const GPUShader = c.SDL_GPUShader;
pub const GPUGraphicsPipeline = c.SDL_GPUGraphicsPipeline;
pub const GPUCommandBuffer = c.SDL_GPUCommandBuffer;
pub const GPURenderPass = c.SDL_GPURenderPass;
pub const GPUCopyPass = c.SDL_GPUCopyPass;

// Enums
pub const GPUPrimitiveType = c.SDL_GPUPrimitiveType;
pub const GPULoadOp = c.SDL_GPULoadOp;
pub const GPUStoreOp = c.SDL_GPUStoreOp;
pub const GPUTextureFormat = c.SDL_GPUTextureFormat;
pub const GPUShaderStage = c.SDL_GPUShaderStage;
pub const GPUShaderFormat = c.SDL_GPUShaderFormat;
pub const GPUVertexElementFormat = c.SDL_GPUVertexElementFormat;
pub const GPUVertexInputRate = c.SDL_GPUVertexInputRate;
pub const GPUFillMode = c.SDL_GPUFillMode;
pub const GPUCullMode = c.SDL_GPUCullMode;
pub const GPUFrontFace = c.SDL_GPUFrontFace;
pub const GPUBlendFactor = c.SDL_GPUBlendFactor;
pub const GPUBlendOp = c.SDL_GPUBlendOp;
pub const GPUFilter = c.SDL_GPUFilter;
pub const GPUSamplerMipmapMode = c.SDL_GPUSamplerMipmapMode;
pub const GPUSamplerAddressMode = c.SDL_GPUSamplerAddressMode;
pub const GPUTextureType = c.SDL_GPUTextureType;
pub const GPUTextureUsageFlags = c.SDL_GPUTextureUsageFlags;
pub const GPUBufferUsageFlags = c.SDL_GPUBufferUsageFlags;
pub const GPUTransferBufferUsage = c.SDL_GPUTransferBufferUsage;

// Structs
pub const GPUColorTargetInfo = c.SDL_GPUColorTargetInfo;
pub const GPUDepthStencilTargetInfo = c.SDL_GPUDepthStencilTargetInfo;
pub const GPUBufferBinding = c.SDL_GPUBufferBinding;
pub const GPUTextureSamplerBinding = c.SDL_GPUTextureSamplerBinding;
pub const GPUTextureTransferInfo = c.SDL_GPUTextureTransferInfo;
pub const GPUTransferBufferLocation = c.SDL_GPUTransferBufferLocation;
pub const GPUTextureRegion = c.SDL_GPUTextureRegion;
pub const GPUBufferRegion = c.SDL_GPUBufferRegion;
pub const GPUVertexAttribute = c.SDL_GPUVertexAttribute;
pub const GPUVertexBufferDescription = c.SDL_GPUVertexBufferDescription;
pub const GPUVertexInputState = c.SDL_GPUVertexInputState;
pub const GPURasterizerState = c.SDL_GPURasterizerState;
pub const GPUColorTargetBlendState = c.SDL_GPUColorTargetBlendState;
pub const GPUColorTargetDescription = c.SDL_GPUColorTargetDescription;
pub const GPUGraphicsPipelineTargetInfo = c.SDL_GPUGraphicsPipelineTargetInfo;
pub const GPUGraphicsPipelineCreateInfo = c.SDL_GPUGraphicsPipelineCreateInfo;
pub const GPUSamplerCreateInfo = c.SDL_GPUSamplerCreateInfo;
pub const GPUShaderCreateInfo = c.SDL_GPUShaderCreateInfo;
pub const GPUTextureCreateInfo = c.SDL_GPUTextureCreateInfo;
pub const GPUBufferCreateInfo = c.SDL_GPUBufferCreateInfo;
pub const GPUTransferBufferCreateInfo = c.SDL_GPUTransferBufferCreateInfo;
pub const FColor = c.SDL_FColor;

// Shader format constants
pub const GPU_SHADERFORMAT_PRIVATE = c.SDL_GPU_SHADERFORMAT_PRIVATE;
pub const GPU_SHADERFORMAT_SPIRV = c.SDL_GPU_SHADERFORMAT_SPIRV;
pub const GPU_SHADERFORMAT_DXBC = c.SDL_GPU_SHADERFORMAT_DXBC;
pub const GPU_SHADERFORMAT_DXIL = c.SDL_GPU_SHADERFORMAT_DXIL;
pub const GPU_SHADERFORMAT_MSL = c.SDL_GPU_SHADERFORMAT_MSL;
pub const GPU_SHADERFORMAT_METALLIB = c.SDL_GPU_SHADERFORMAT_METALLIB;

// Primitive type constants
pub const GPU_PRIMITIVETYPE_TRIANGLELIST = c.SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
pub const GPU_PRIMITIVETYPE_TRIANGLESTRIP = c.SDL_GPU_PRIMITIVETYPE_TRIANGLESTRIP;

// Load/Store op constants
pub const GPU_LOADOP_LOAD = c.SDL_GPU_LOADOP_LOAD;
pub const GPU_LOADOP_CLEAR = c.SDL_GPU_LOADOP_CLEAR;
pub const GPU_LOADOP_DONT_CARE = c.SDL_GPU_LOADOP_DONT_CARE;
pub const GPU_STOREOP_STORE = c.SDL_GPU_STOREOP_STORE;
pub const GPU_STOREOP_DONT_CARE = c.SDL_GPU_STOREOP_DONT_CARE;

// Texture format constants
pub const GPU_TEXTUREFORMAT_R8G8B8A8_UNORM = c.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;

// Texture type constants
pub const GPU_TEXTURETYPE_2D = c.SDL_GPU_TEXTURETYPE_2D;

// Texture usage constants
pub const GPU_TEXTUREUSAGE_SAMPLER = c.SDL_GPU_TEXTUREUSAGE_SAMPLER;
pub const GPU_TEXTUREUSAGE_COLOR_TARGET = c.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET;

// Buffer usage constants
pub const GPU_BUFFERUSAGE_VERTEX = c.SDL_GPU_BUFFERUSAGE_VERTEX;
pub const GPU_BUFFERUSAGE_INDEX = c.SDL_GPU_BUFFERUSAGE_INDEX;

// Transfer buffer usage constants
pub const GPU_TRANSFERBUFFERUSAGE_UPLOAD = c.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD;

// Shader stage constants
pub const GPU_SHADERSTAGE_VERTEX = c.SDL_GPU_SHADERSTAGE_VERTEX;
pub const GPU_SHADERSTAGE_FRAGMENT = c.SDL_GPU_SHADERSTAGE_FRAGMENT;

// Vertex element format constants
pub const GPU_VERTEXELEMENTFORMAT_FLOAT2 = c.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2;
pub const GPU_VERTEXELEMENTFORMAT_FLOAT4 = c.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT4;

// Vertex input rate constants
pub const GPU_VERTEXINPUTRATE_VERTEX = c.SDL_GPU_VERTEXINPUTRATE_VERTEX;

// Fill mode constants
pub const GPU_FILLMODE_FILL = c.SDL_GPU_FILLMODE_FILL;

// Cull mode constants
pub const GPU_CULLMODE_NONE = c.SDL_GPU_CULLMODE_NONE;

// Front face constants
pub const GPU_FRONTFACE_COUNTER_CLOCKWISE = c.SDL_GPU_FRONTFACE_COUNTER_CLOCKWISE;

// Blend factor constants
pub const GPU_BLENDFACTOR_SRC_ALPHA = c.SDL_GPU_BLENDFACTOR_SRC_ALPHA;
pub const GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA = c.SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA;
pub const GPU_BLENDFACTOR_ONE = c.SDL_GPU_BLENDFACTOR_ONE;
pub const GPU_BLENDFACTOR_ZERO = c.SDL_GPU_BLENDFACTOR_ZERO;

// Blend op constants
pub const GPU_BLENDOP_ADD = c.SDL_GPU_BLENDOP_ADD;

// Filter constants
pub const GPU_FILTER_LINEAR = c.SDL_GPU_FILTER_LINEAR;
pub const GPU_FILTER_NEAREST = c.SDL_GPU_FILTER_NEAREST;

// Sampler mipmap mode constants
pub const GPU_SAMPLERMIPMAPMODE_LINEAR = c.SDL_GPU_SAMPLERMIPMAPMODE_LINEAR;
pub const GPU_SAMPLERMIPMAPMODE_NEAREST = c.SDL_GPU_SAMPLERMIPMAPMODE_NEAREST;

// Sampler address mode constants
pub const GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE = c.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
pub const GPU_SAMPLERADDRESSMODE_REPEAT = c.SDL_GPU_SAMPLERADDRESSMODE_REPEAT;

// Device functions
pub const createGPUDevice = c.SDL_CreateGPUDevice;
pub const destroyGPUDevice = c.SDL_DestroyGPUDevice;
pub const getGPUShaderFormats = c.SDL_GetGPUShaderFormats;

// Pipeline functions
pub const createGPUGraphicsPipeline = c.SDL_CreateGPUGraphicsPipeline;
pub const releaseGPUGraphicsPipeline = c.SDL_ReleaseGPUGraphicsPipeline;

// Shader functions
pub const createGPUShader = c.SDL_CreateGPUShader;
pub const releaseGPUShader = c.SDL_ReleaseGPUShader;

// Sampler functions
pub const createGPUSampler = c.SDL_CreateGPUSampler;
pub const releaseGPUSampler = c.SDL_ReleaseGPUSampler;

// Texture functions
pub const createGPUTexture = c.SDL_CreateGPUTexture;
pub const releaseGPUTexture = c.SDL_ReleaseGPUTexture;

// Buffer functions
pub const createGPUBuffer = c.SDL_CreateGPUBuffer;
pub const releaseGPUBuffer = c.SDL_ReleaseGPUBuffer;

// Transfer buffer functions
pub const createGPUTransferBuffer = c.SDL_CreateGPUTransferBuffer;
pub const releaseGPUTransferBuffer = c.SDL_ReleaseGPUTransferBuffer;
pub const mapGPUTransferBuffer = c.SDL_MapGPUTransferBuffer;
pub const unmapGPUTransferBuffer = c.SDL_UnmapGPUTransferBuffer;

// Command buffer functions
pub const acquireGPUCommandBuffer = c.SDL_AcquireGPUCommandBuffer;
pub const submitGPUCommandBuffer = c.SDL_SubmitGPUCommandBuffer;
pub const pushGPUVertexUniformData = c.SDL_PushGPUVertexUniformData;
pub const pushGPUFragmentUniformData = c.SDL_PushGPUFragmentUniformData;

// Render pass functions
pub const beginGPURenderPass = c.SDL_BeginGPURenderPass;
pub const endGPURenderPass = c.SDL_EndGPURenderPass;
pub const bindGPUGraphicsPipeline = c.SDL_BindGPUGraphicsPipeline;
pub const bindGPUVertexBuffers = c.SDL_BindGPUVertexBuffers;
pub const bindGPUFragmentSamplers = c.SDL_BindGPUFragmentSamplers;
pub const setGPUViewport = c.SDL_SetGPUViewport;
pub const setGPUScissor = c.SDL_SetGPUScissor;
pub const drawGPUPrimitives = c.SDL_DrawGPUPrimitives;
pub const drawGPUIndexedPrimitives = c.SDL_DrawGPUIndexedPrimitives;

// Copy pass functions
pub const beginGPUCopyPass = c.SDL_BeginGPUCopyPass;
pub const endGPUCopyPass = c.SDL_EndGPUCopyPass;
pub const uploadToGPUBuffer = c.SDL_UploadToGPUBuffer;
pub const uploadToGPUTexture = c.SDL_UploadToGPUTexture;

// Window functions
pub const claimWindowForGPUDevice = c.SDL_ClaimWindowForGPUDevice;
pub const waitAndAcquireGPUSwapchainTexture = c.SDL_WaitAndAcquireGPUSwapchainTexture;
pub const getGPUSwapchainTextureFormat = c.SDL_GetGPUSwapchainTextureFormat;
