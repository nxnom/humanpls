// The add-ons of three.js the 3D viewer uses. scripts/build-three.sh bundles this into vendor/three.bundle.min.js.
import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { TransformControls } from 'three/addons/controls/TransformControls.js';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
import { MeshoptDecoder } from 'three/addons/libs/meshopt_decoder.module.js';
window.THREE = Object.assign({}, THREE, { GLTFLoader, OrbitControls, TransformControls, RoomEnvironment, MeshoptDecoder });
