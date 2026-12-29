project('niobium.vulkan', 'd', 'c', version: '1.0.0', 
	meson_version: '>=1.4.0',
)

pkgc = import('pkgconfig')
add_project_arguments('--defaultlib=', language: 'd')
add_project_link_arguments('--link-defaultlib-shared=false', language: 'd')

# Subprojects.
nulib_proj = dependency('nulib', required: false)
if not nulib_proj.found()
	nulib_proj = subproject('nulib')
endif

# Dependencies.
nurt_dep = dependency('nurt', required: true, fallback: ['nurt', 'nurt_dep'])
numem_dep = dependency('numem', required: true, fallback: ['numem', 'numem_dep'])
niobium_dep = dependency('niobium', required: true, fallback: ['niobium', 'niobium_dep'])
vulkan_dep = dependency('nuvk', required: true, fallback: ['nuvk', 'vulkan_dep'])
nulib_dep = nulib_proj.get_variable('nulib_dep')
nulib_io_dep = nulib_proj.get_variable('nulib_io_dep')
nulib_threading_dep = nulib_proj.get_variable('nulib_threading_dep')

# Ensure we're compiling with the correct configs.
foreach cfg : nurt_dep.get_variable(internal: 'dc_configs').split(';')
	add_project_arguments('--conf='+cfg, language: 'd')
endforeach


niovk_headers = include_directories('src/')
niovk_sources = files(
	# niovk.common.heap
	'src/niovk/common/heap/allocator.d',
	'src/niovk/common/heap/memory.d',

	# niovk.common
	'src/niovk/common/package.d',
	'src/niovk/common/chain.d',
	'src/niovk/common/device.d',
	'src/niovk/common/texture.d',
	'src/niovk/common/buffer.d',
	'src/niovk/common/shader.d',
	'src/niovk/common/surface.d',
	'src/niovk/common/rc.d',

	# niovk.vk13
	'src/niovk/vk13/package.d',
	'src/niovk/vk13/device.d',

	# Public interface
	'src/niovk/package.d',
	'src/niovk/driver.d',
)

# libniobium
niovk_lib = shared_library(
	'niobium.vulkan', 
	niovk_sources,
	include_directories: niovk_headers,
	dependencies: [niobium_dep, numem_dep, nulib_threading_dep, nulib_dep, vulkan_dep],
	install: true,
)

# Installation.
pkgc.generate(
	name: 'niobium.vulkan',
	libraries: [niovk_lib],
	version: meson.project_version(),
	description: 'Niobium Vulkan Backend'
)